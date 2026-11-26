require "compiler/crystal/syntax"
require "./serde_wall"

# The two remaining driver-adoption guards (upstream tests/driver_adoption.rs).
# Use the compiler's public syntax-only parser, without typechecking or macro
# expansion: literals/comments cannot hide a later policy site or truncate a
# multiline WARN block. This is a source tripwire, not an alias-proof boundary.
module DriverAdoption
  # Unlike the serde wall, the triage guard permits a provider's classify layer
  # to construct Unknown/Corrupt events. Full paths keep foreign adapters in scope.
  def self.policy_home?(path : String) : Bool
    return true if SerdeWall.policy_home?(path)
    return true if path == "crig/wire/json_decoder.cr"
    return false unless path.starts_with?("crig/providers/")

    path.includes?("/wire/") || path.ends_with?("/wire.cr") ||
      path.ends_with?("_decoder.cr") || path.ends_with?("/classifier.cr") ||
      path.ends_with?("/interactions_frame.cr")
  end

  # One parsed source's nodes, retained in traversal order for the two guards.
  class Nodes < Crystal::Visitor
    getter nodes = [] of Crystal::ASTNode

    def visit(node : Crystal::ASTNode) : Bool
      @nodes << node
      true
    end
  end

  # Parse errors propagate: an unreadable guard target cannot pass silently.
  def self.nodes(source : String) : Array(Crystal::ASTNode)
    visitor = Nodes.new
    Crystal::Parser.parse(source).accept(visitor)
    visitor.nodes
  end

  private def self.line(node : Crystal::ASTNode) : Int32
    node.location.try(&.line_number) || raise "a parsed guard site has no source location"
  end

  # A value explicitly typed as a wire event, or returned by a classifier.
  private def self.classified?(node : Crystal::ASTNode?, names : Set(String)) : Bool
    case node
    when Crystal::Var
      names.includes?(node.name)
    when Crystal::Call
      node.name == "classify"
    else
      false
    end
  end

  # The Crystal spellings of Rust's WireEvent::{Unknown,Corrupt}: constructors,
  # explicit enum variants, and kind reads on typed/classified values. The name
  # set is conservative across a file; an alias/import still belongs in review.
  def self.triage_sites(source : String) : Array(Int32)
    parsed = nodes(source)
    names = Set(String).new
    parsed.each do |node|
      case node
      when Crystal::Arg
        names << node.name if node.restriction.try(&.to_s.includes?("WireEvent"))
      when Crystal::Assign
        if node.target.is_a?(Crystal::Var) && classified?(node.value, names)
          names << node.target.as(Crystal::Var).name
        end
      end
    end
    parsed.compact_map do |node|
      found = case node
              when Crystal::Path
                node.names.includes?("WireEvent") && {"Unknown", "Corrupt"}.includes?(node.names.last)
              when Crystal::Call
                constructor?(node) || kind_predicate?(node, names)
              when Crystal::Case
                kind_read?(node.cond, names) && node.whens.any? do |branch|
                  branch.conds.any? { |condition| condition.to_s.matches?(/\.(?:unknown|corrupt)\?/) }
                end
              when Crystal::MacroLiteral
                node.value.includes?("WireEvent") && node.value.matches?(/Unknown|Corrupt|\.(?:unknown|corrupt|unrecognized|malformed)\b/)
              else
                false
              end
      line(node) if found
    end.uniq.sort
  end

  private def self.constructor?(node : Crystal::Call) : Bool
    {"unknown", "corrupt", "unrecognized", "malformed"}.includes?(node.name) &&
      !!node.obj.try(&.to_s.includes?("WireEvent"))
  end

  private def self.kind_read?(node : Crystal::ASTNode?, names : Set(String)) : Bool
    node.is_a?(Crystal::Call) && node.name == "kind" && classified?(node.obj, names)
  end

  private def self.kind_predicate?(node : Crystal::Call, names : Set(String)) : Bool
    {"unknown?", "corrupt?"}.includes?(node.name) && kind_read?(node.obj, names)
  end

  # A WARN invocation count plus the source lines whose bodies inspect values.
  record WarnReport, warnings : Int32, violations : Array(Int32)

  def self.warn_sites(source : String) : WarnReport
    parsed = nodes(source)
    warnings = parsed.compact_map { |node| node.as?(Crystal::Call) }.select { |call| call.name == "warn" }
    violations = warnings.compact_map do |warning|
      visitor = Nodes.new
      warning.accept(visitor)
      line(warning) if visitor.nodes.any? { |node| debug_capture?(node) }
    end
    # Macro literals are not expanded by the syntax parser. A generated WARN
    # must delegate to a normal parsed helper rather than hide its body here.
    macros = parsed.compact_map { |node| node.as?(Crystal::MacroLiteral) }
      .select { |node| node.value.matches?(/\.warn\b/) }
    violations.concat(macros.map { |node| line(node) })
    WarnReport.new(warnings.size + macros.size, violations.uniq.sort)
  end

  # Crystal's Debug equivalents, including explicit JSON serialization. Kind
  # and class inspection is structural, like Rust's mem::discriminant. String
  # interpolation is visited as code; ordinary string prose remains inert.
  private def self.debug_capture?(node : Crystal::ASTNode) : Bool
    if node.is_a?(Crystal::MacroLiteral)
      return node.value.matches?(/\.(?:inspect|pretty_inspect|to_json|to_pretty_json)\b/)
    end
    return false unless node.is_a?(Crystal::Call)

    if {"inspect", "pretty_inspect", "to_json", "to_pretty_json"}.includes?(node.name)
      receiver = node.obj
      return !(receiver.is_a?(Crystal::Call) && {"kind", "class"}.includes?(receiver.name))
    end
    format = if node.name == "%"
               node.obj.as?(Crystal::StringLiteral)
             elsif {"sprintf", "printf"}.includes?(node.name)
               node.args.first?.as?(Crystal::StringLiteral)
             end
    !!format.try(&.value.matches?(/%[^%a-zA-Z]*p/))
  end
end
