require "json"

module Crig
  module Providers
    module OpenAI
      # The fields only Chat Completions takes (upstream
      # `providers/openai/extension/chat.rs`, v0.44 #2750), and the token details
      # only a Chat reply carries.
      #
      # The types here encode a body section; they are read only inside this
      # `extension` directory, which
      # `spec/crig/completion/extras_off_decode_path_spec.cr` enforces, so no
      # encoder or decoder can read a typed view.
      #
      # Two shape divergences, both recorded: upstream's `Prediction` and
      # `UserLocation` are single-variant tagged enums, while here they are
      # structs that write the same tagged object (Crystal enums carry no data),
      # and the token counts (`logit_bias`'s token id, `top_logprobs`) are `Int32`
      # where upstream takes a `u32` and a `u8`.
      struct ChatOptions
        # Bias per token id, from -100 to 100.
        getter logit_bias : Hash(String, Int32)
        # Predicted output, which speeds up a regeneration that mostly repeats it.
        getter prediction : Prediction?
        # Whether the reply carries each output token's log probability.
        getter logprobs : Bool?
        # How many of the most likely tokens to report per position, 0 to 20.
        getter top_logprobs : Int32?
        # Penalizes tokens by how often they already appear, -2.0 to 2.0.
        getter frequency_penalty : Float64?
        # Penalizes tokens that already appear, -2.0 to 2.0.
        getter presence_penalty : Float64?
        # The output modalities, for models that also speak.
        getter modalities : Array(Modality)
        # The spoken output, when `modalities` holds audio.
        getter audio : AudioOutput?
        # Web search, for the search models.
        getter web_search_options : WebSearchOptions?

        def initialize(
          @logit_bias : Hash(String, Int32) = Hash(String, Int32).new,
          @prediction : Prediction? = nil,
          @logprobs : Bool? = nil,
          @top_logprobs : Int32? = nil,
          @frequency_penalty : Float64? = nil,
          @presence_penalty : Float64? = nil,
          @modalities : Array(Modality) = [] of Modality,
          @audio : AudioOutput? = nil,
          @web_search_options : WebSearchOptions? = nil,
        )
        end

        # Bias token id `token` by `bias`.
        def logit_bias(token : Int32, bias : Int32) : self
          self.class.new(
            @logit_bias.merge({token.to_s => bias}), @prediction, @logprobs, @top_logprobs,
            @frequency_penalty, @presence_penalty, @modalities, @audio, @web_search_options,
          )
        end

        # Predict the output as `content`.
        def prediction(content : String) : self
          copy(prediction: Prediction.content(content))
        end

        # Whether the reply carries log probabilities.
        def logprobs(carries : Bool) : self
          copy(logprobs: carries)
        end

        # Report the `count` most likely tokens per position.
        def top_logprobs(count : Int32) : self
          copy(top_logprobs: count)
        end

        # Set the frequency penalty.
        def frequency_penalty(penalty : Float64) : self
          copy(frequency_penalty: penalty)
        end

        # Set the presence penalty.
        def presence_penalty(penalty : Float64) : self
          copy(presence_penalty: penalty)
        end

        # Answer in `modalities`.
        def modalities(modalities : Array(Modality)) : self
          copy(modalities: modalities)
        end

        # Speak with `voice` in `format`.
        def audio(voice : String, format : AudioFormat) : self
          copy(audio: AudioOutput.new(voice, format))
        end

        # Search the web with `options`.
        def web_search_options(options : WebSearchOptions) : self
          copy(web_search_options: options)
        end

        # The object the body carries under the Chat section, with the unset
        # options left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              unless @logit_bias.empty?
                json.field "logit_bias" do
                  json.object do
                    # Sorted, so two options that bias the same ids encode alike.
                    @logit_bias.keys.sort!.each do |token|
                      json.field token, @logit_bias[token]
                    end
                  end
                end
              end
              if prediction = @prediction
                json.field "prediction", prediction.to_json_value
              end
              # `false` is a set option ("do not carry them"), so it is written;
              # only an unset one is left out.
              if carries = @logprobs
                json.field "logprobs", carries
              elsif @logprobs == false
                json.field "logprobs", false
              end
              if count = @top_logprobs
                json.field "top_logprobs", count
              end
              if penalty = @frequency_penalty
                json.field "frequency_penalty", penalty
              end
              if penalty = @presence_penalty
                json.field "presence_penalty", penalty
              end
              unless @modalities.empty?
                json.field "modalities" do
                  json.array { @modalities.each { |modality| json.string(modality.to_wire) } }
                end
              end
              if audio = @audio
                json.field "audio", audio.to_json_value
              end
              if search = @web_search_options
                json.field "web_search_options", search.to_json_value
              end
            end
          end
        end

        # Whether the section writes no field.
        def empty? : Bool
          @logit_bias.empty? && @prediction.nil? && @logprobs.nil? && @top_logprobs.nil? &&
            @frequency_penalty.nil? && @presence_penalty.nil? && @modalities.empty? &&
            @audio.nil? && @web_search_options.nil?
        end

        private def copy(
          prediction : Prediction? = @prediction,
          logprobs : Bool? = @logprobs,
          top_logprobs : Int32? = @top_logprobs,
          frequency_penalty : Float64? = @frequency_penalty,
          presence_penalty : Float64? = @presence_penalty,
          modalities : Array(Modality) = @modalities,
          audio : AudioOutput? = @audio,
          web_search_options : WebSearchOptions? = @web_search_options,
        ) : self
          self.class.new(
            @logit_bias, prediction, logprobs, top_logprobs, frequency_penalty, presence_penalty,
            modalities, audio, web_search_options,
          )
        end
      end

      # Predicted output: text the reply is expected to mostly repeat. Upstream's
      # `Prediction::Content { content }` is a tagged enum with one variant, so
      # the port states the variant's fields and writes the same object.
      struct Prediction
        # The predicted text.
        getter content : String

        def initialize(@content : String)
        end

        # A prediction of `content`.
        def self.content(content : String) : self
          new(content)
        end

        # `{"type": "content", "content": ...}`.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "content"
              json.field "content", @content
            end
          end
        end
      end

      # An output modality.
      enum Modality
        # Text.
        Text
        # Speech.
        Audio

        # The lower-case word OpenAI reads.
        def to_wire : String
          case self
          in .text?  then "text"
          in .audio? then "audio"
          end
        end
      end

      # The spoken output's voice and encoding.
      struct AudioOutput
        # The voice, such as `alloy`.
        getter voice : String
        # The encoding.
        getter format : AudioFormat

        def initialize(@voice : String, @format : AudioFormat)
        end

        # `{"voice": ..., "format": ...}`.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "voice", @voice
              json.field "format", @format.to_wire
            end
          end
        end
      end

      # A spoken output's encoding.
      enum AudioFormat
        # WAV.
        Wav
        # AAC.
        Aac
        # MP3.
        Mp3
        # FLAC.
        Flac
        # Opus.
        Opus
        # Raw 16-bit PCM.
        Pcm16

        # The lower-case word OpenAI reads (`pcm16` has no separator).
        def to_wire : String
          case self
          in .wav?   then "wav"
          in .aac?   then "aac"
          in .mp3?   then "mp3"
          in .flac?  then "flac"
          in .opus?  then "opus"
          in .pcm16? then "pcm16"
          end
        end
      end

      # How a search model searches the web.
      struct WebSearchOptions
        # How much search context goes into the prompt.
        getter search_context_size : SearchContextSize?
        # Where the user is, to localize results.
        getter user_location : UserLocation?

        def initialize(
          @search_context_size : SearchContextSize? = nil,
          @user_location : UserLocation? = nil,
        )
        end

        # Put `size` search context into the prompt.
        def search_context_size(size : SearchContextSize) : self
          self.class.new(size, @user_location)
        end

        # Localize results to `location`.
        def user_location(location : ApproximateLocation) : self
          self.class.new(@search_context_size, UserLocation.new(location))
        end

        # The object the body carries, with the unset options left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if size = @search_context_size
                json.field "search_context_size", size.to_wire
              end
              if location = @user_location
                json.field "user_location", location.to_json_value
              end
            end
          end
        end
      end

      # How much search context goes into the prompt.
      enum SearchContextSize
        # Least context, cheapest.
        Low
        # The default.
        Medium
        # Most context.
        High

        # The lower-case word OpenAI reads.
        def to_wire : String
          case self
          in .low?    then "low"
          in .medium? then "medium"
          in .high?   then "high"
          end
        end
      end

      # Where the user is: an approximate location, the one shape upstream's
      # tagged `UserLocation` enum holds, written as the same tagged object.
      struct UserLocation
        # The location.
        getter approximate : ApproximateLocation

        def initialize(@approximate : ApproximateLocation)
        end

        # `{"type": "approximate", "approximate": {...}}`.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "approximate"
              json.field "approximate", @approximate.to_json_value
            end
          end
        end
      end

      # An approximate location; every field is optional.
      struct ApproximateLocation
        # The city, such as `San Francisco`.
        getter city : String?
        # The two-letter ISO country code, such as `US`.
        getter country : String?
        # The region, such as `California`.
        getter region : String?
        # The IANA time zone, such as `America/Los_Angeles`.
        getter timezone : String?

        def initialize(
          @city : String? = nil,
          @country : String? = nil,
          @region : String? = nil,
          @timezone : String? = nil,
        )
        end

        # Set the city.
        def city(city : String) : self
          self.class.new(city, @country, @region, @timezone)
        end

        # Set the two-letter country code.
        def country(country : String) : self
          self.class.new(@city, country, @region, @timezone)
        end

        # Set the region.
        def region(region : String) : self
          self.class.new(@city, @country, region, @timezone)
        end

        # Set the IANA time zone.
        def timezone(timezone : String) : self
          self.class.new(@city, @country, @region, timezone)
        end

        # The object the body carries, with the unset fields left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if value = @city
                json.field "city", value
              end
              if value = @country
                json.field "country", value
              end
              if value = @region
                json.field "region", value
              end
              if value = @timezone
                json.field "timezone", value
              end
            end
          end
        end
      end

      # Where a Chat reply's prompt tokens went.
      struct PromptTokensDetails
        include JSON::Serializable

        # Tokens read from the prompt cache.
        getter cached_tokens : Int64? = nil
        # Audio input tokens.
        getter audio_tokens : Int64? = nil
        # Tokens written to the prompt cache.
        getter cache_write_tokens : Int64? = nil

        def initialize(
          @cached_tokens : Int64? = nil,
          @audio_tokens : Int64? = nil,
          @cache_write_tokens : Int64? = nil,
        )
        end
      end

      # Where a Chat reply's completion tokens went.
      struct CompletionTokensDetails
        include JSON::Serializable

        # Tokens spent reasoning.
        getter reasoning_tokens : Int64? = nil
        # Audio output tokens.
        getter audio_tokens : Int64? = nil
        # Predicted tokens that appeared in the output.
        getter accepted_prediction_tokens : Int64? = nil
        # Predicted tokens that did not, billed as output.
        getter rejected_prediction_tokens : Int64? = nil

        def initialize(
          @reasoning_tokens : Int64? = nil,
          @audio_tokens : Int64? = nil,
          @accepted_prediction_tokens : Int64? = nil,
          @rejected_prediction_tokens : Int64? = nil,
        )
        end
      end
    end
  end
end
