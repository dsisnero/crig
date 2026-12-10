require "json"
require "../../error_report"

module Crig
  module Cassette
    module EffectLog
      # An error's place in a kept stream, including errors after a terminal
      # item (upstream `RecordedStreamError`).
      struct RecordedStreamError
        # Zero-based position among successful events and error items together.
        getter item : Int32
        # The original error item; it need not be the stream's folded outcome.
        getter error : Crig::ErrorReport

        def initialize(@item : Int32, @error : Crig::ErrorReport)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "item", @item
            json.field "error" { @error.to_json(json) }
          end
        end

        # Unknown keys are refused, as upstream's `deny_unknown_fields` does.
        def self.new(pull : JSON::PullParser) : self
          item = nil.as(Int32?)
          error = nil.as(Crig::ErrorReport?)
          pull.read_object do |key|
            case key
            when "item"  then item = pull.read_int.to_i32
            when "error" then error = Crig::ErrorReport.new(pull)
            else              raise Crig::ProviderError.response("unknown field `#{key}` in a recorded stream error")
            end
          end
          if item.nil? || error.nil?
            raise Crig::ProviderError.response("A recorded stream error requires its item and error")
          end

          new(item, error)
        end

        def ==(other : self) : Bool
          @item == other.item && @error.to_json == other.error.to_json
        end
      end
    end
  end
end
