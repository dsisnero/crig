require "base64"

module Crig::Providers::Gemini
  struct Content
    getter parts : Array(Part)
    getter role : Role?

    def initialize(@parts : Array(Part), @role : Role? = nil)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "parts", @parts
        if role = @role
          json.field "role", role
        end
      end
    end

    def self.new(pull : JSON::PullParser)
      parts = [] of Part
      role = nil

      pull.read_begin_object
      until pull.kind.end_object?
        key = pull.read_object_key
        case key
        when "parts"
          pull.read_begin_array
          until pull.kind.end_array?
            parts << Part.new(pull)
          end
          pull.read_end_array
        when "role"
          role = Role.new(pull)
        else
          pull.skip
        end
      end
      pull.read_end_object

      new(parts, role: role)
    end
  end
end
