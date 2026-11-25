require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../gemini"

module Crig
  module Providers
    module Gemini
      # Gemini's typed request options and reply extras (upstream
      # `providers/gemini/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # One `GeminiOptions` serves both routes: its `"*"` section goes to
      # GenerateContent and Interactions alike, and each route's section only to
      # that route, keyed by the API its wire states. `GeminiExtras` reads the
      # reply document of either route; a field the route taken does not return
      # reads nil.
      #
      # The types here that share a name with a request-side one
      # (`GenerationConfig`, `ThinkingConfig`, `SafetyRating`, …) are this
      # module's own, as upstream's are: the request side writes what it sets and
      # the reply views read words the port does not normalize. Everything else
      # is reused from the family (`Gemini::SafetySetting`, `ResponseModality`,
      # `ImageConfig`, `CitationMetadata`, `LogprobsResult`,
      # `Interactions::ThinkingSummaries`/`AgentConfig`/`SpeechConfig`/
      # `InteractionStatus`), whose cells already carry the behavior.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the API family's name, which both wires report.
        PROVIDER = Gemini::PROVIDER_NAME
        # The request options.
        alias Options = GeminiOptions
        # The typed view of a reply.
        alias Extras = GeminiExtras

        # `pointer`'s array read as `type`s, or nil when the reply leaves it out.
        # The one reader an array of typed views goes through, beside
        # `Crig::Completion::Options.reply_typed` for a single one.
        def self.typed_array(raw : JSON::Any, pointer : String, type : T.class) : Array(T)? forall T
          value = Crig::Completion::Options.reply_array(raw, pointer)
          return unless value

          Array(T).from_json(value.to_json)
        end

        # Gemini's request options: the section both routes read, and one per
        # route. The `generationConfig` setters write the same entry as the
        # nested `GenerateContentOptions` form, so only GenerateContent sends
        # them; `generate_content` replaces the whole section, including entries
        # set before it.
        struct GeminiOptions
          include Crig::Completion::Options::ExtensionOptions

          # Fields both routes spell the same.
          getter shared : GeminiShared
          # Fields only GenerateContent reads.
          getter generate_content : GenerateContentOptions
          # Fields only Interactions reads.
          getter interactions : InteractionsOptions

          def initialize(
            @shared : GeminiShared = GeminiShared.new,
            @generate_content : GenerateContentOptions = GenerateContentOptions.new,
            @interactions : InteractionsOptions = InteractionsOptions.new,
          )
          end

          # The key the request stores these options under.
          def provider : String
            PROVIDER
          end

          # The three sections: the shared one and each route's, by the API its
          # wire states. An empty one is dropped by `ProviderOptions#set`.
          def sections : Hash(String, JSON::Any)
            {
              Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value,
              "gemini.generate_content"                          => @generate_content.to_json_value,
              "gemini.interactions"                              => @interactions.to_json_value,
            }
          end

          # Whether the API stores the request and its reply.
          def store(store : Bool) : self
            copy(shared: @shared.store(store))
          end

          # Add the label `key` = `value`, user metadata the API bills by.
          def label(key : String, value : String) : self
            copy(shared: @shared.label(key, value))
          end

          # Replace the GenerateContent section, including entries set before it.
          def generate_content(section : GenerateContentOptions) : self
            copy(generate_content: section)
          end

          # Replace the Interactions section, including entries set before it.
          def interactions(section : InteractionsOptions) : self
            copy(interactions: section)
          end

          # `generationConfig.thinkingConfig.includeThoughts`: return thought
          # summaries. Interactions reads its own `thinking_summaries` instead.
          def include_thoughts(thoughts : Bool) : self
            config_entry(&.include_thoughts(thoughts))
          end

          # `generationConfig.topK`.
          def top_k(top_k : Int32) : self
            config_entry(&.top_k(top_k))
          end

          # `generationConfig.presencePenalty`.
          def presence_penalty(penalty : Float64) : self
            config_entry(&.presence_penalty(penalty))
          end

          # `generationConfig.frequencyPenalty`.
          def frequency_penalty(penalty : Float64) : self
            config_entry(&.frequency_penalty(penalty))
          end

          # `generationConfig.responseLogprobs`: return the chosen tokens' log
          # probabilities.
          def response_logprobs(enable : Bool) : self
            config_entry(&.response_logprobs(enable))
          end

          # `generationConfig.logprobs`: how many top candidates to return per
          # token.
          def logprobs(top : Int32) : self
            config_entry(&.logprobs(top))
          end

          # `generationConfig.candidateCount`.
          def candidate_count(count : CandidateCount) : self
            config_entry(&.candidate_count(count))
          end

          # `generationConfig.responseModalities`.
          def response_modalities(modalities : Enumerable(ResponseModality)) : self
            config_entry(&.response_modalities(modalities.to_a))
          end

          # `generationConfig.mediaResolution`.
          def media_resolution(resolution : MediaResolution) : self
            config_entry(&.media_resolution(resolution))
          end

          # Apply `set` to the GenerateContent `generationConfig` entries, keeping
          # every other entry and the section's safety settings.
          private def config_entry(& : GenerationConfig -> GenerationConfig) : self
            section = @generate_content
            current = section.generation_config || GeminiGenerationConfig.new
            updated = current.common(yield(current.common))
            copy(generate_content: section.generation_config(updated))
          end

          private def copy(
            shared : GeminiShared = @shared,
            generate_content : GenerateContentOptions = @generate_content,
            interactions : InteractionsOptions = @interactions,
          ) : self
            self.class.new(shared, generate_content, interactions)
          end
        end

        # The fields both Gemini routes read, at the top level of the body.
        struct GeminiShared
          # Whether the API stores the request and its reply.
          getter store : Bool?
          # User metadata, each key and value at most 63 lowercase letters,
          # digits, underscores and dashes.
          getter labels : Hash(String, String)

          def initialize(@store : Bool? = nil, @labels : Hash(String, String) = Hash(String, String).new)
          end

          def store(store : Bool) : self
            self.class.new(store, @labels)
          end

          def label(key : String, value : String) : self
            self.class.new(@store, @labels.merge({key => value}))
          end

          # The object both routes carry, with the unset fields left out. `false`
          # is a set value, so it is written.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            unless @store.nil?
              fields["store"] = JSON::Any.new(@store)
            end
            unless @labels.empty?
              labels = {} of String => JSON::Any
              @labels.keys.sort!.each { |key| labels[key] = JSON::Any.new(@labels[key]) }
              fields["labels"] = JSON::Any.new(labels)
            end
            JSON::Any.new(fields)
          end
        end

        # The GenerateContent-only fields: `generationConfig` entries and
        # `safetySettings`.
        struct GenerateContentOptions
          # The `generationConfig` entries, merged key by key with the ones the
          # request and its generation options write.
          getter generation_config : GeminiGenerationConfig?
          # `safetySettings`, which take the place of the `null` the API reads as
          # "no setting".
          getter safety_settings : Array(Gemini::SafetySetting)

          def initialize(
            @generation_config : GeminiGenerationConfig? = nil,
            @safety_settings : Array(Gemini::SafetySetting) = [] of Gemini::SafetySetting,
          )
          end

          def generation_config(config : GenerationConfig) : self
            self.class.new((@generation_config || GeminiGenerationConfig.new).common(config), @safety_settings)
          end

          def generation_config(config : GeminiGenerationConfig) : self
            self.class.new(config, @safety_settings)
          end

          # `generationConfig.enableEnhancedCivicAnswers`.
          def enable_enhanced_civic_answers(enable : Bool) : self
            config = @generation_config || GeminiGenerationConfig.new
            self.class.new(config.enable_enhanced_civic_answers(enable), @safety_settings)
          end

          # Add a safety setting: block `category` at `threshold`.
          def safety_setting(category : Gemini::HarmCategory, threshold : Gemini::HarmBlockThreshold) : self
            self.class.new(@generation_config, @safety_settings + [Gemini::SafetySetting.new(category, threshold)])
          end

          # The object GenerateContent carries, with the unset fields left out.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            if config = @generation_config
              fields["generationConfig"] = config.to_json_value unless config.empty?
            end
            unless @safety_settings.empty?
              fields["safetySettings"] = JSON::Any.new(@safety_settings.map { |setting| JSON.parse(setting.to_json) })
            end
            JSON::Any.new(fields)
          end
        end

        # The `generationConfig` entries: the ones every GenerateContent route
        # takes and the API's own.
        struct GeminiGenerationConfig
          # The entries every GenerateContent route takes.
          getter common : GenerationConfig
          # `enableEnhancedCivicAnswers`.
          getter enable_enhanced_civic_answers : Bool?

          def initialize(@common : GenerationConfig = GenerationConfig.new, @enable_enhanced_civic_answers : Bool? = nil)
          end

          def common(common : GenerationConfig) : self
            self.class.new(common, @enable_enhanced_civic_answers)
          end

          def enable_enhanced_civic_answers(enable : Bool) : self
            self.class.new(@common, enable)
          end

          # Whether no entry is set.
          def empty? : Bool
            @common.empty? && @enable_enhanced_civic_answers.nil?
          end

          # The object GenerateContent carries.
          def to_json_value : JSON::Any
            fields = @common.to_json_value.as_h
            if enable = @enable_enhanced_civic_answers
              fields["enableEnhancedCivicAnswers"] = JSON::Any.new(enable)
            end
            JSON::Any.new(fields)
          end
        end

        # The `generationConfig` entries this route's provider layer owns. None of
        # them is one the request or its generation options write: `temperature`,
        # `maxOutputTokens`, `topP`, `seed`, `stopSequences` and the thinking
        # level or budget are set there.
        struct GenerationConfig
          # `thinkingConfig.includeThoughts`, next to the thinking budget or level
          # the request's reasoning writes.
          getter thinking_config : ThinkingConfig?
          # `topK`.
          getter top_k : Int32?
          # `presencePenalty`.
          getter presence_penalty : Float64?
          # `frequencyPenalty`.
          getter frequency_penalty : Float64?
          # `responseLogprobs`.
          getter response_logprobs : Bool?
          # `logprobs`: how many top candidates per token.
          getter logprobs : Int32?
          # `candidateCount`.
          getter candidate_count : CandidateCount?
          # `responseModalities`.
          getter response_modalities : Array(ResponseModality)
          # `imageConfig`.
          getter image_config : Gemini::ImageConfig?
          # `speechConfig`.
          getter speech_config : SpeechConfig?
          # `mediaResolution`.
          getter media_resolution : MediaResolution?

          def initialize(
            @thinking_config : ThinkingConfig? = nil,
            @top_k : Int32? = nil,
            @presence_penalty : Float64? = nil,
            @frequency_penalty : Float64? = nil,
            @response_logprobs : Bool? = nil,
            @logprobs : Int32? = nil,
            @candidate_count : CandidateCount? = nil,
            @response_modalities : Array(ResponseModality) = [] of ResponseModality,
            @image_config : Gemini::ImageConfig? = nil,
            @speech_config : SpeechConfig? = nil,
            @media_resolution : MediaResolution? = nil,
          )
          end

          # `thinkingConfig.includeThoughts`: return thought summaries.
          def include_thoughts(thoughts : Bool) : self
            copy(thinking_config: (@thinking_config || ThinkingConfig.new).include_thoughts(thoughts))
          end

          def top_k(top_k : Int32) : self
            copy(top_k: top_k)
          end

          def presence_penalty(penalty : Float64) : self
            copy(presence_penalty: penalty)
          end

          def frequency_penalty(penalty : Float64) : self
            copy(frequency_penalty: penalty)
          end

          def response_logprobs(enable : Bool) : self
            copy(response_logprobs: enable)
          end

          def logprobs(top : Int32) : self
            copy(logprobs: top)
          end

          def candidate_count(count : CandidateCount) : self
            copy(candidate_count: count)
          end

          def response_modalities(modalities : Array(ResponseModality)) : self
            copy(response_modalities: modalities)
          end

          def image_config(config : Gemini::ImageConfig) : self
            copy(image_config: config)
          end

          def speech_config(config : SpeechConfig) : self
            copy(speech_config: config)
          end

          def media_resolution(resolution : MediaResolution) : self
            copy(media_resolution: resolution)
          end

          # Whether no entry is set.
          def empty? : Bool
            @thinking_config.nil? && @top_k.nil? && @presence_penalty.nil? &&
              @frequency_penalty.nil? && @response_logprobs.nil? && @logprobs.nil? &&
              @candidate_count.nil? && @response_modalities.empty? && @image_config.nil? &&
              @speech_config.nil? && @media_resolution.nil?
          end

          # The object the body carries, with the unset entries left out. `false`
          # is a set value, so it is written.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            if config = @thinking_config
              fields["thinkingConfig"] = config.to_json_value
            end
            if value = @top_k
              fields["topK"] = JSON::Any.new(value.to_i64)
            end
            if value = @presence_penalty
              fields["presencePenalty"] = JSON::Any.new(value)
            end
            if value = @frequency_penalty
              fields["frequencyPenalty"] = JSON::Any.new(value)
            end
            unless @response_logprobs.nil?
              fields["responseLogprobs"] = JSON::Any.new(@response_logprobs)
            end
            if value = @logprobs
              fields["logprobs"] = JSON::Any.new(value.to_i64)
            end
            if value = @candidate_count
              fields["candidateCount"] = value.to_json_value
            end
            unless @response_modalities.empty?
              fields["responseModalities"] = JSON::Any.new(
                @response_modalities.map { |modality| JSON::Any.new(modality.to_wire) },
              )
            end
            if value = @image_config
              fields["imageConfig"] = JSON.parse(value.to_json)
            end
            if value = @speech_config
              fields["speechConfig"] = value.to_json_value
            end
            if value = @media_resolution
              fields["mediaResolution"] = JSON::Any.new(value.to_wire)
            end
            JSON::Any.new(fields)
          end

          private def copy(
            thinking_config : ThinkingConfig? = @thinking_config,
            top_k : Int32? = @top_k,
            presence_penalty : Float64? = @presence_penalty,
            frequency_penalty : Float64? = @frequency_penalty,
            response_logprobs : Bool? = @response_logprobs,
            logprobs : Int32? = @logprobs,
            candidate_count : CandidateCount? = @candidate_count,
            response_modalities : Array(ResponseModality) = @response_modalities,
            image_config : Gemini::ImageConfig? = @image_config,
            speech_config : SpeechConfig? = @speech_config,
            media_resolution : MediaResolution? = @media_resolution,
          ) : self
            self.class.new(
              thinking_config, top_k, presence_penalty, frequency_penalty, response_logprobs,
              logprobs, candidate_count, response_modalities, image_config, speech_config,
              media_resolution,
            )
          end
        end

        # The provider half of `thinkingConfig`.
        struct ThinkingConfig
          # `includeThoughts`.
          getter include_thoughts : Bool?

          def initialize(@include_thoughts : Bool? = nil)
          end

          def include_thoughts(thoughts : Bool) : self
            self.class.new(thoughts)
          end

          # The object the body carries, with the unset field left out.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            unless @include_thoughts.nil?
              fields["includeThoughts"] = JSON::Any.new(@include_thoughts)
            end
            JSON::Any.new(fields)
          end
        end

        # How many candidates to generate. Rig reads the first candidate of a
        # reply, so one is the only count it can ask for.
        enum CandidateCount
          # One candidate, sent as `1`.
          One

          # The number the body carries.
          def to_json_value : JSON::Any
            case self
            in .one? then JSON::Any.new(1_i64)
            end
          end
        end

        # The resolution media inputs are read at, as GenerateContent spells it.
        enum MediaResolution
          # `MEDIA_RESOLUTION_LOW`.
          Low
          # `MEDIA_RESOLUTION_MEDIUM`.
          Medium
          # `MEDIA_RESOLUTION_HIGH`.
          High

          # The word the body carries.
          def to_wire : String
            case self
            in .low?    then "MEDIA_RESOLUTION_LOW"
            in .medium? then "MEDIA_RESOLUTION_MEDIUM"
            in .high?   then "MEDIA_RESOLUTION_HIGH"
            end
          end
        end

        # How generated speech sounds: one voice, or one per speaker.
        struct SpeechConfig
          # `voiceConfig`: the one voice.
          getter voice_config : VoiceConfig?
          # `multiSpeakerVoiceConfig`: a voice per speaker.
          getter multi_speaker_voice_config : MultiSpeakerVoiceConfig?
          # `languageCode`, such as `"en-US"`.
          getter language_code : String?

          def initialize(
            @voice_config : VoiceConfig? = nil,
            @multi_speaker_voice_config : MultiSpeakerVoiceConfig? = nil,
            @language_code : String? = nil,
          )
          end

          # Speak with the prebuilt voice `voice_name`.
          def self.voice(voice_name : String) : self
            new(voice_config: VoiceConfig.prebuilt(voice_name))
          end

          # Speak each `{speaker, voice_name}` pair's lines with its prebuilt
          # voice.
          def self.speakers(speakers : Enumerable(Tuple(String, String))) : self
            configs = speakers.map do |(speaker, voice)|
              SpeakerVoiceConfig.new(speaker, VoiceConfig.prebuilt(voice))
            end
            new(multi_speaker_voice_config: MultiSpeakerVoiceConfig.new(configs.to_a))
          end

          # `languageCode`.
          def language_code(code : String) : self
            self.class.new(@voice_config, @multi_speaker_voice_config, code)
          end

          # The object the body carries, with the unset fields left out.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            if voice = @voice_config
              fields["voiceConfig"] = voice.to_json_value
            end
            if speakers = @multi_speaker_voice_config
              fields["multiSpeakerVoiceConfig"] = speakers.to_json_value
            end
            if code = @language_code
              fields["languageCode"] = JSON::Any.new(code)
            end
            JSON::Any.new(fields)
          end
        end

        # A voice.
        struct VoiceConfig
          # `prebuiltVoiceConfig`.
          getter prebuilt_voice_config : PrebuiltVoiceConfig

          def initialize(@prebuilt_voice_config : PrebuiltVoiceConfig)
          end

          # The prebuilt voice `voice_name`, such as `"Kore"`.
          def self.prebuilt(voice_name : String) : self
            new(PrebuiltVoiceConfig.new(voice_name))
          end

          def to_json_value : JSON::Any
            JSON::Any.new({"prebuiltVoiceConfig" => @prebuilt_voice_config.to_json_value})
          end
        end

        # A prebuilt voice, by name.
        struct PrebuiltVoiceConfig
          # `voiceName`.
          getter voice_name : String

          def initialize(@voice_name : String)
          end

          def to_json_value : JSON::Any
            JSON::Any.new({"voiceName" => JSON::Any.new(@voice_name)})
          end
        end

        # A voice per speaker.
        struct MultiSpeakerVoiceConfig
          # `speakerVoiceConfigs`.
          getter speaker_voice_configs : Array(SpeakerVoiceConfig)

          def initialize(@speaker_voice_configs : Array(SpeakerVoiceConfig))
          end

          def to_json_value : JSON::Any
            JSON::Any.new(
              {"speakerVoiceConfigs" => JSON::Any.new(@speaker_voice_configs.map(&.to_json_value))},
            )
          end
        end

        # One speaker's voice.
        struct SpeakerVoiceConfig
          # `speaker`: the name the prompt gives the speaker.
          getter speaker : String
          # `voiceConfig`.
          getter voice_config : VoiceConfig

          def initialize(@speaker : String, @voice_config : VoiceConfig)
          end

          def to_json_value : JSON::Any
            JSON::Any.new(
              {
                "speaker"     => JSON::Any.new(@speaker),
                "voiceConfig" => @voice_config.to_json_value,
              },
            )
          end
        end

        # The Interactions-only fields, at the top level of the create body but
        # for `generation_config`.
        struct InteractionsOptions
          # `agent`: the agent to run in place of the model.
          getter agent : String?
          # `agent_config`.
          getter agent_config : Interactions::AgentConfig?
          # `background`: run the interaction in the background.
          getter background : Bool?
          # `previous_interaction_id`: continue a stored interaction.
          getter previous_interaction_id : String?
          # `safety_settings`, in the Interactions spelling.
          getter safety_settings : Array(Gemini::SafetySetting)
          # `generation_config` entries this route's provider layer owns.
          getter generation_config : InteractionsGenerationConfig?

          def initialize(
            @agent : String? = nil,
            @agent_config : Interactions::AgentConfig? = nil,
            @background : Bool? = nil,
            @previous_interaction_id : String? = nil,
            @safety_settings : Array(Gemini::SafetySetting) = [] of Gemini::SafetySetting,
            @generation_config : InteractionsGenerationConfig? = nil,
          )
          end

          # `agent`.
          def agent(agent : String) : self
            copy(agent: agent)
          end

          # `agent_config`.
          def agent_config(config : Interactions::AgentConfig) : self
            copy(agent_config: config)
          end

          # `background`.
          def background(background : Bool) : self
            copy(background: background)
          end

          # `previous_interaction_id`.
          def previous_interaction_id(id : String) : self
            copy(previous_interaction_id: id)
          end

          # Add a safety setting: block `category` at `threshold`.
          def safety_setting(category : Gemini::HarmCategory, threshold : Gemini::HarmBlockThreshold) : self
            copy(safety_settings: @safety_settings + [Gemini::SafetySetting.new(category, threshold)])
          end

          # `generation_config.thinking_summaries`.
          def thinking_summaries(summaries : Interactions::ThinkingSummaries) : self
            self.class.new(
              @agent, @agent_config, @background, @previous_interaction_id,
              @safety_settings, (@generation_config || InteractionsGenerationConfig.new).thinking_summaries(summaries),
            )
          end

          # Add a voice to `generation_config.speech_config`.
          def speech(speech : Interactions::SpeechConfig) : self
            self.class.new(
              @agent, @agent_config, @background, @previous_interaction_id,
              @safety_settings, (@generation_config || InteractionsGenerationConfig.new).speech(speech),
            )
          end

          # The section's object, with the unset fields left out and the safety
          # settings in the Interactions spelling: `{"type": "hate_speech",
          # "threshold": "block_only_high"}`.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            if value = @agent
              fields["agent"] = JSON::Any.new(value)
            end
            if value = @agent_config
              fields["agent_config"] = JSON.parse(value.to_json)
            end
            unless @background.nil?
              fields["background"] = JSON::Any.new(@background)
            end
            if value = @previous_interaction_id
              fields["previous_interaction_id"] = JSON::Any.new(value)
            end
            unless @safety_settings.empty?
              fields["safety_settings"] = JSON::Any.new(
                @safety_settings.map do |setting|
                  JSON::Any.new(
                    {
                      "type"      => JSON::Any.new(setting.category.to_interactions_wire),
                      "threshold" => JSON::Any.new(setting.threshold.to_interactions_wire),
                    },
                  )
                end,
              )
            end
            if config = @generation_config
              fields["generation_config"] = config.to_json_value unless config.empty?
            end
            JSON::Any.new(fields)
          end

          private def copy(
            agent : String? = @agent,
            agent_config : Interactions::AgentConfig? = @agent_config,
            background : Bool? = @background,
            previous_interaction_id : String? = @previous_interaction_id,
            safety_settings : Array(Gemini::SafetySetting) = @safety_settings,
            generation_config : InteractionsGenerationConfig? = @generation_config,
          ) : self
            self.class.new(agent, agent_config, background, previous_interaction_id, safety_settings, generation_config)
          end
        end

        # The provider entries of the Interactions `generation_config`.
        struct InteractionsGenerationConfig
          # `thinking_summaries`.
          getter thinking_summaries : Interactions::ThinkingSummaries?
          # `speech_config`.
          getter speech_config : Array(Interactions::SpeechConfig)

          def initialize(
            @thinking_summaries : Interactions::ThinkingSummaries? = nil,
            @speech_config : Array(Interactions::SpeechConfig) = [] of Interactions::SpeechConfig,
          )
          end

          def thinking_summaries(summaries : Interactions::ThinkingSummaries) : self
            self.class.new(summaries, @speech_config)
          end

          def speech(speech : Interactions::SpeechConfig) : self
            self.class.new(@thinking_summaries, @speech_config + [speech])
          end

          # Whether no entry is set.
          def empty? : Bool
            @thinking_summaries.nil? && @speech_config.empty?
          end

          # The object the body carries.
          def to_json_value : JSON::Any
            fields = {} of String => JSON::Any
            if value = @thinking_summaries
              fields["thinking_summaries"] = JSON::Any.new(value.to_s.downcase)
            end
            unless @speech_config.empty?
              fields["speech_config"] = JSON::Any.new(@speech_config.map { |speech| JSON.parse(speech.to_json) })
            end
            JSON::Any.new(fields)
          end
        end

        # The Gemini API's reply fields rig does not normalize, from the reply
        # document of either route. Each field says which route returns it; on the
        # other route it reads nil, as does a field the reply left out. A candidate
        # field is the first candidate's, the one rig reads.
        struct GeminiExtras
          include Crig::Completion::Options::ReplyExtras

          # GenerateContent `modelVersion`.
          getter model_version : String?
          # GenerateContent `responseId`.
          getter response_id : String?
          # The tier that served the request: GenerateContent
          # `usageMetadata.serviceTier`, Interactions `service_tier`.
          getter service_tier : String?
          # GenerateContent `usageMetadata.promptTokensDetails`.
          getter prompt_tokens_details : Array(ModalityTokenCount)?
          # GenerateContent `usageMetadata.cacheTokensDetails`.
          getter cache_tokens_details : Array(ModalityTokenCount)?
          # GenerateContent `usageMetadata.candidatesTokensDetails`.
          getter candidates_tokens_details : Array(ModalityTokenCount)?
          # GenerateContent `usageMetadata.toolUsePromptTokensDetails`.
          getter tool_use_prompt_tokens_details : Array(ModalityTokenCount)?
          # GenerateContent `promptFeedback`.
          getter prompt_feedback : PromptFeedback?
          # GenerateContent `safetyRatings` of the candidate.
          getter safety_ratings : Array(SafetyRating)?
          # GenerateContent `finishMessage` of the candidate.
          getter finish_message : String?
          # GenerateContent `citationMetadata` of the candidate.
          getter citation_metadata : Gemini::CitationMetadata?
          # GenerateContent `groundingMetadata` of the candidate.
          getter grounding_metadata : GroundingMetadata?
          # GenerateContent `urlContextMetadata` of the candidate.
          getter url_context_metadata : UrlContextMetadata?
          # GenerateContent `avgLogprobs` of the candidate.
          getter avg_logprobs : Float64?
          # GenerateContent `logprobsResult` of the candidate.
          getter logprobs_result : Gemini::LogprobsResult?
          # Interactions `id`.
          getter id : String?
          # Interactions `status`.
          getter status : Interactions::InteractionStatus?
          # Interactions `created`, an RFC 3339 timestamp.
          getter created : String?
          # Interactions `updated`, an RFC 3339 timestamp.
          getter updated : String?
          # Interactions `usage.input_tokens_by_modality`.
          getter input_tokens_by_modality : Array(ModalityTokens)?
          # Interactions `usage.output_tokens_by_modality`.
          getter output_tokens_by_modality : Array(ModalityTokens)?
          # Interactions `usage.cached_tokens_by_modality`.
          getter cached_tokens_by_modality : Array(ModalityTokens)?
          # Interactions `usage.grounding_tool_count`.
          getter grounding_tool_count : Array(GroundingToolCount)?

          def initialize(
            @model_version : String? = nil,
            @response_id : String? = nil,
            @service_tier : String? = nil,
            @prompt_tokens_details : Array(ModalityTokenCount)? = nil,
            @cache_tokens_details : Array(ModalityTokenCount)? = nil,
            @candidates_tokens_details : Array(ModalityTokenCount)? = nil,
            @tool_use_prompt_tokens_details : Array(ModalityTokenCount)? = nil,
            @prompt_feedback : PromptFeedback? = nil,
            @safety_ratings : Array(SafetyRating)? = nil,
            @finish_message : String? = nil,
            @citation_metadata : Gemini::CitationMetadata? = nil,
            @grounding_metadata : GroundingMetadata? = nil,
            @url_context_metadata : UrlContextMetadata? = nil,
            @avg_logprobs : Float64? = nil,
            @logprobs_result : Gemini::LogprobsResult? = nil,
            @id : String? = nil,
            @status : Interactions::InteractionStatus? = nil,
            @created : String? = nil,
            @updated : String? = nil,
            @input_tokens_by_modality : Array(ModalityTokens)? = nil,
            @output_tokens_by_modality : Array(ModalityTokens)? = nil,
            @cached_tokens_by_modality : Array(ModalityTokens)? = nil,
            @grounding_tool_count : Array(GroundingToolCount)? = nil,
          )
          end

          # Read the view from `raw`, the reply's document on `api`. Each route
          # spells its fields its own way; a document from any other API is an
          # error, as upstream's guard makes it.
          def self.from_reply(api : String, raw : JSON::Any) : self
            fields = Crig::Completion::Options
            case api
            when "gemini.generate_content"
              new(
                model_version: fields.reply_text(raw, "/modelVersion"),
                response_id: fields.reply_text(raw, "/responseId"),
                service_tier: fields.reply_text(raw, "/usageMetadata/serviceTier"),
                prompt_tokens_details: Extension.typed_array(raw, "/usageMetadata/promptTokensDetails", ModalityTokenCount),
                cache_tokens_details: Extension.typed_array(raw, "/usageMetadata/cacheTokensDetails", ModalityTokenCount),
                candidates_tokens_details: Extension.typed_array(raw, "/usageMetadata/candidatesTokensDetails", ModalityTokenCount),
                tool_use_prompt_tokens_details: Extension.typed_array(raw, "/usageMetadata/toolUsePromptTokensDetails", ModalityTokenCount),
                prompt_feedback: fields.reply_typed(raw, "/promptFeedback", PromptFeedback),
                safety_ratings: Extension.typed_array(raw, "/candidates/0/safetyRatings", SafetyRating),
                finish_message: fields.reply_text(raw, "/candidates/0/finishMessage"),
                citation_metadata: fields.reply_typed(raw, "/candidates/0/citationMetadata", Gemini::CitationMetadata),
                grounding_metadata: fields.reply_typed(raw, "/candidates/0/groundingMetadata", GroundingMetadata),
                url_context_metadata: fields.reply_typed(raw, "/candidates/0/urlContextMetadata", UrlContextMetadata),
                avg_logprobs: fields.reply_number(raw, "/candidates/0/avgLogprobs"),
                logprobs_result: fields.reply_typed(raw, "/candidates/0/logprobsResult", Gemini::LogprobsResult),
              )
            when "gemini.interactions"
              new(
                id: fields.reply_text(raw, "/id"),
                status: fields.reply_text(raw, "/status").try { |status| Interactions::InteractionStatus.from_wire(status) },
                service_tier: fields.reply_text(raw, "/service_tier"),
                created: fields.reply_text(raw, "/created"),
                updated: fields.reply_text(raw, "/updated"),
                input_tokens_by_modality: Extension.typed_array(raw, "/usage/input_tokens_by_modality", ModalityTokens),
                output_tokens_by_modality: Extension.typed_array(raw, "/usage/output_tokens_by_modality", ModalityTokens),
                cached_tokens_by_modality: Extension.typed_array(raw, "/usage/cached_tokens_by_modality", ModalityTokens),
                grounding_tool_count: Extension.typed_array(raw, "/usage/grounding_tool_count", GroundingToolCount),
              )
            else
              raise JSON::ParseException.new("the Gemini API returns no `#{api}` reply", 0, 0)
            end
          end
        end

        # A token count of one modality, as GenerateContent reports it.
        struct ModalityTokenCount
          include JSON::Serializable

          # `modality`, such as `TEXT`.
          getter modality : String? = nil
          # `tokenCount`.
          @[JSON::Field(key: "tokenCount")]
          getter token_count : Int64? = nil

          def initialize(@modality : String? = nil, @token_count : Int64? = nil)
          end
        end

        # Why the prompt was blocked, and how it rated.
        struct PromptFeedback
          include JSON::Serializable

          # `blockReason`, such as `SAFETY`, when the prompt was blocked.
          @[JSON::Field(key: "blockReason")]
          getter block_reason : String? = nil
          # `safetyRatings`.
          @[JSON::Field(key: "safetyRatings")]
          getter safety_ratings : Array(SafetyRating)? = nil

          def initialize(@block_reason : String? = nil, @safety_ratings : Array(SafetyRating)? = nil)
          end
        end

        # How a prompt or candidate rated in one harm category, as the reply
        # spells it.
        struct SafetyRating
          include JSON::Serializable

          # `category`, such as `HARM_CATEGORY_HARASSMENT`.
          getter category : String? = nil
          # `probability`, such as `NEGLIGIBLE`.
          getter probability : String? = nil
          # `blocked`: whether this rating blocked the content.
          getter blocked : Bool? = nil

          def initialize(@category : String? = nil, @probability : String? = nil, @blocked : Bool? = nil)
          end
        end

        # What grounded a candidate in search or retrieval.
        struct GroundingMetadata
          include JSON::Serializable

          # `webSearchQueries`.
          @[JSON::Field(key: "webSearchQueries")]
          getter web_search_queries : Array(String)? = nil
          # `searchEntryPoint`.
          @[JSON::Field(key: "searchEntryPoint")]
          getter search_entry_point : SearchEntryPoint? = nil
          # `groundingChunks`.
          @[JSON::Field(key: "groundingChunks")]
          getter grounding_chunks : Array(GroundingChunk)? = nil
          # `groundingSupports`.
          @[JSON::Field(key: "groundingSupports")]
          getter grounding_supports : Array(GroundingSupport)? = nil

          def initialize(
            @web_search_queries : Array(String)? = nil,
            @search_entry_point : SearchEntryPoint? = nil,
            @grounding_chunks : Array(GroundingChunk)? = nil,
            @grounding_supports : Array(GroundingSupport)? = nil,
          )
          end
        end

        # The search suggestion to show with a grounded answer.
        struct SearchEntryPoint
          include JSON::Serializable

          # `renderedContent`: HTML and CSS to embed.
          @[JSON::Field(key: "renderedContent")]
          getter rendered_content : String? = nil

          def initialize(@rendered_content : String? = nil)
          end
        end

        # One grounding source.
        struct GroundingChunk
          include JSON::Serializable

          # `web`: a web page.
          getter web : WebChunk? = nil
          # `retrievedContext`: a retrieved document.
          @[JSON::Field(key: "retrievedContext")]
          getter retrieved_context : RetrievedContext? = nil

          def initialize(@web : WebChunk? = nil, @retrieved_context : RetrievedContext? = nil)
          end
        end

        # A web page a candidate is grounded in.
        struct WebChunk
          include JSON::Serializable

          # `uri`.
          getter uri : String? = nil
          # `title`.
          getter title : String? = nil

          def initialize(@uri : String? = nil, @title : String? = nil)
          end
        end

        # A retrieved document a candidate is grounded in.
        struct RetrievedContext
          include JSON::Serializable

          # `uri`.
          getter uri : String? = nil
          # `title`.
          getter title : String? = nil
          # `text`.
          getter text : String? = nil

          def initialize(@uri : String? = nil, @title : String? = nil, @text : String? = nil)
          end
        end

        # A span of the candidate and the chunks that support it.
        struct GroundingSupport
          include JSON::Serializable

          # `segment`.
          getter segment : Segment? = nil
          # `groundingChunkIndices`, into `groundingChunks`.
          @[JSON::Field(key: "groundingChunkIndices")]
          getter grounding_chunk_indices : Array(Int32)? = nil
          # `confidenceScores`, one per index.
          @[JSON::Field(key: "confidenceScores")]
          getter confidence_scores : Array(Float64)? = nil

          def initialize(
            @segment : Segment? = nil,
            @grounding_chunk_indices : Array(Int32)? = nil,
            @confidence_scores : Array(Float64)? = nil,
          )
          end
        end

        # A span of a candidate's content.
        struct Segment
          include JSON::Serializable

          # `partIndex`.
          @[JSON::Field(key: "partIndex")]
          getter part_index : Int32? = nil
          # `startIndex`, in bytes.
          @[JSON::Field(key: "startIndex")]
          getter start_index : Int64? = nil
          # `endIndex`, in bytes.
          @[JSON::Field(key: "endIndex")]
          getter end_index : Int64? = nil
          # `text`.
          getter text : String? = nil

          def initialize(
            @part_index : Int32? = nil,
            @start_index : Int64? = nil,
            @end_index : Int64? = nil,
            @text : String? = nil,
          )
          end
        end

        # The URLs the URL context tool retrieved.
        struct UrlContextMetadata
          include JSON::Serializable

          # `urlMetadata`.
          @[JSON::Field(key: "urlMetadata")]
          getter url_metadata : Array(UrlMetadata)? = nil

          def initialize(@url_metadata : Array(UrlMetadata)? = nil)
          end
        end

        # One URL the URL context tool retrieved.
        struct UrlMetadata
          include JSON::Serializable

          # `retrievedUrl`.
          @[JSON::Field(key: "retrievedUrl")]
          getter retrieved_url : String? = nil
          # `urlRetrievalStatus`, such as `URL_RETRIEVAL_STATUS_SUCCESS`.
          @[JSON::Field(key: "urlRetrievalStatus")]
          getter url_retrieval_status : String? = nil

          def initialize(@retrieved_url : String? = nil, @url_retrieval_status : String? = nil)
          end
        end

        # A token count of one modality, as Interactions reports it.
        struct ModalityTokens
          include JSON::Serializable

          # `modality`, such as `text`.
          getter modality : String? = nil
          # `tokens`.
          getter tokens : Int64? = nil

          def initialize(@modality : String? = nil, @tokens : Int64? = nil)
          end
        end

        # How often a grounding tool ran.
        struct GroundingToolCount
          include JSON::Serializable

          # `type`, such as `google_search`.
          @[JSON::Field(key: "type")]
          getter kind : String? = nil
          # `count`.
          getter count : Int64? = nil
          # `search_query_count`.
          getter search_query_count : Int64? = nil

          def initialize(@kind : String? = nil, @count : Int64? = nil, @search_query_count : Int64? = nil)
          end
        end
      end
    end
  end
end
