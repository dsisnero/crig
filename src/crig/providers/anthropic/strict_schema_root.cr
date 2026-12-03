module Crig::Providers::Anthropic
  # Pinned strict-tool normalization of local root references and conjunctions.
  class StrictSchemaRoot
    DEFINITIONS = %w[$defs definitions]
    ANNOTATIONS = %w[description title $schema $id $comment default examples deprecated readOnly writeOnly]

    def self.normalize(schema : JSON::Any) : JSON::Any
      value = inline(JSON.parse(schema.to_json))
      if root = value.as_h?
        if branches = root.delete("allOf")
          conflicts = {} of String => JSON::Any
          merge_all_of(root, branches, conflicts)
          root["rootAllOfConstraints"] = JSON::Any.new(conflicts) unless conflicts.empty?
        end
        root["type"] = JSON::Any.new("object") if !root.has_key?("type") && (root.has_key?("properties") || root.has_key?("$ref"))
      end
      value
    end

    private def self.inline(value : JSON::Any) : JSON::Any
      seen = Set(String).new
      loop do
        root = value.as_h? || break
        reference = root["$ref"]?.try(&.as_s?) || break
        break unless reference.starts_with?('#') && seen.add?(reference)
        target = pointer(value, reference.lchop('#')).try(&.as_h?) || break
        referenced = target.dup
        siblings = root.dup
        siblings.delete("$ref")
        DEFINITIONS.each do |key|
          if definitions = siblings.delete(key)
            referenced[key] = definitions(definitions, referenced.delete(key))
          end
        end
        merge_siblings(referenced, siblings)
        value = JSON::Any.new(referenced)
      end
      value
    end

    private def self.pointer(value : JSON::Any, path : String) : JSON::Any?
      return value if path.empty?
      return unless path.starts_with?('/')
      path.lchop('/').split('/').each do |token|
        key = token.gsub("~1", "/").gsub("~0", "~")
        found = if fields = value.as_h?
                  fields[key]?
                elsif entries = value.as_a?
                  key.to_i?.try { |index| entries[index]? if index >= 0 }
                end
        return unless found
        value = found
      end
      value
    end

    private def self.definitions(root : JSON::Any, local : JSON::Any?) : JSON::Any
      if (outer = root.as_h?) && (inner = local.try(&.as_h?))
        JSON::Any.new(inner.merge(outer))
      else
        root
      end
    end

    private def self.merge_siblings(target : Hash(String, JSON::Any), siblings : Hash(String, JSON::Any)) : Nil
      conflicts = {} of String => JSON::Any
      siblings.each do |key, value|
        case key
        when "properties"     then merge_properties(target, value)
        when "required"       then merge_required(target, value)
        when "allOf"          then merge_all_of(target, value, conflicts)
        when "anyOf", "oneOf" then conflicts[key] = value
        else
          if ANNOTATIONS.includes?(key) || !target.has_key?(key)
            target[key] = value
          elsif target[key] != value
            conflicts[key] = value
          end
        end
      end
      target["rootRefSiblingConstraints"] = JSON::Any.new(conflicts) unless conflicts.empty?
    end

    private def self.merge_properties(target : Hash(String, JSON::Any), sibling : JSON::Any) : Nil
      unless entries = sibling.as_h?
        target["properties"] ||= sibling
        return
      end
      existing = target["properties"] ||= JSON::Any.new({} of String => JSON::Any)
      return unless properties = existing.as_h?
      entries.each do |key, value|
        old = properties[key]?
        properties[key] = old && old != value ? JSON::Any.new({"allOf" => JSON::Any.new([old, value])}) : value
      end
    end

    private def self.merge_required(target : Hash(String, JSON::Any), sibling : JSON::Any) : Nil
      unless names = sibling.as_a?
        target["required"] ||= sibling
        return
      end
      existing = target["required"] ||= JSON::Any.new([] of JSON::Any)
      return unless required = existing.as_a?
      names.each { |name| required << name unless required.includes?(name) }
    end

    private def self.merge_all_of(target : Hash(String, JSON::Any), sibling : JSON::Any, conflicts : Hash(String, JSON::Any)) : Nil
      unless branches = sibling.as_a?
        conflicts["allOf"] = sibling
        return
      end
      unsupported = [] of JSON::Any
      branches.each do |branch|
        unless fields = branch.as_h?
          unsupported << branch
          next
        end
        fields = fields.dup
        if fields.has_key?("$ref")
          DEFINITIONS.each do |key|
            if value = target[key]?
              fields[key] = definitions(value, fields.delete(key))
            end
          end
          fields = inline(JSON::Any.new(fields)).as_h
        end
        merge_siblings(target, fields)
      end
      conflicts["allOf"] = JSON::Any.new(unsupported) unless unsupported.empty?
    end
  end
end
