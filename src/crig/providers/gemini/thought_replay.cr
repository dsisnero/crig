require "json"
require "../../provider_error"

module Crig
  module Providers
    module Gemini
      # Which earlier thought signatures a request re-sends (upstream
      # `providers/gemini/completion.rs`'s `ThoughtReplay`).
      #
      # On Gemini 3 every thought signature a request carries is expanded back
      # into the reasoning it came from, and that reasoning is billed again as
      # input on every later call; no explicit cache holds it. Measured upstream
      # on gemini-3.8-flash: a history whose earlier turns carried their
      # signatures cost 6,708 prompt tokens, the same history without them 2,681,
      # and Gemini answered normally. Over a 30-turn chat, dropping them cut
      # input by 42%, and by 83% together with automatic caching.
      #
      # Google's thinking guide says to send thought signatures back exactly as
      # received. `CurrentTurn` departs from that for turns the model has
      # finished; its effect on answer quality is unmeasured. Hence `All` is the
      # default, and a wire that names none replays every signature.
      #
      # It serializes the way upstream's derive does — the variant name as a
      # JSON string — so a stored wire round-trips. A name this build does not
      # know is a response failure, as the provider's other enum parsers treat
      # one.
      enum ThoughtReplay
        All
        CurrentTurn

        def self.parse(value : String) : self
          case value
          when "All"         then All
          when "CurrentTurn" then CurrentTurn
          else
            raise Crig::ProviderError.response("Unknown Gemini thought replay: #{value}")
          end
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_s)
        end
      end
    end
  end
end
