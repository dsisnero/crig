module Crig
  module Effect
    # The effect classification a typed binding and a recording use (upstream
    # `effect::EffectFamily`, #2538). Its *label* and its *wire spelling* differ
    # for exactly one family: a tool's label is `tool_call` — the word a caller
    # reads in a message — while its JSON name is `tool`.
    enum EffectFamily
      Completion
      Tool
      Embed
      Rerank
      Memory
      Retrieve
      Custom

      # The family's stable label (upstream `EffectFamily::name`).
      def name : String
        case self
        in .completion? then "completion"
        in .tool?       then "tool_call"
        in .embed?      then "embed"
        in .rerank?     then "rerank"
        in .memory?     then "memory"
        in .retrieve?   then "retrieve"
        in .custom?     then "custom"
        end
      end

      # The family's wire spelling (upstream's `#[serde(rename_all = "snake_case")]`).
      def to_wire : String
        tool? ? "tool" : name
      end

      def self.from_wire(value : String) : self
        case value
        when "completion" then Completion
        when "tool"       then Tool
        when "embed"      then Embed
        when "rerank"     then Rerank
        when "memory"     then Memory
        when "retrieve"   then Retrieve
        when "custom"     then Custom
        else
          raise Crig::ProviderError.response("Unknown effect family: #{value}")
        end
      end

      def to_s(io : IO) : Nil
        io << name
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(to_wire)
      end

      def self.new(pull : JSON::PullParser) : self
        from_wire(pull.read_string)
      end
    end
  end
end
