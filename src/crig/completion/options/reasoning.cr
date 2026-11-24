module Crig
  module Completion
    module Options
      # How much the model reasons before answering (upstream `Reasoning`, v0.44
      # #2750): off, at a portable effort level, or inside an explicit token
      # budget. Its stored form is upstream's externally tagged serde — `"off"`,
      # `{"effort": "high"}` or `{"budget": {"tokens": 2048}}`.
      struct Reasoning
        enum Kind
          Off
          Effort
          Budget
        end

        getter kind : Kind
        # The level a `Effort` reasoning asks for.
        getter effort : Effort?
        # The most tokens a `Budget` reasoning may spend.
        getter tokens : Int32?

        def initialize(@kind : Kind, @effort : Effort? = nil, @tokens : Int32? = nil)
        end

        # No reasoning.
        def self.off : self
          new(Kind::Off)
        end

        # A portable effort level (upstream's `From<Effort>`).
        def self.effort(effort : Effort) : self
          new(Kind::Effort, effort: effort)
        end

        # An explicit reasoning-token budget.
        def self.budget(tokens : Int32) : self
          new(Kind::Budget, tokens: tokens)
        end

        def to_json(json : JSON::Builder) : Nil
          case @kind
          in .off?
            json.string("off")
          in .effort?
            effort = @effort || raise MessageError.new("A reasoning effort names its level")
            json.object { json.field "effort", effort }
          in .budget?
            tokens = @tokens || raise MessageError.new("A reasoning budget names its token count")
            json.object do
              json.field "budget" { json.object { json.field "tokens", tokens } }
            end
          end
        end

        def self.new(pull : JSON::PullParser) : self
          from_value(JSON::Any.new(pull))
        end

        def self.from_json(string : String) : self
          from_value(JSON.parse(string))
        end

        private def self.from_value(value : JSON::Any) : self
          if spelling = value.as_s?
            return off if spelling == "off"

            raise JSON::ParseException.new("Unknown reasoning: #{spelling.inspect}", 0, 0)
          end

          object = value.as_h? || raise JSON::ParseException.new("A reasoning states its kind", 0, 0)
          if effort_value = object["effort"]?
            spelling = effort_value.as_s? ||
                       raise JSON::ParseException.new("A reasoning effort must be a string", 0, 0)
            return effort(Effort.from_wire(spelling))
          end
          if budget = object["budget"]?
            tokens = budget["tokens"]?.try(&.as_i?)
            raise JSON::ParseException.new("A reasoning budget states its tokens", 0, 0) if tokens.nil?

            return new(Kind::Budget, tokens: tokens.to_i)
          end

          raise JSON::ParseException.new("A reasoning states off, an effort or a budget", 0, 0)
        end
      end
    end
  end
end
