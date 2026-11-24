require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../groq"

module Crig
  module Providers
    module Groq
      # Groq's typed request options and reply extras (upstream
      # `providers/groq/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # Every option is in the shared section, so one entry serves both of Groq's
      # routes.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Groq's wires report and stamp on a reply.
        PROVIDER = Crig::Providers::OpenAI::Wire::Dialects::GROQ.name
        # The request options.
        alias Options = GroqOptions
        # The typed view of a reply.
        alias Extras = GroqExtras
      end

      # Whether a reply cites its documents.
      enum CitationOptions
        # Cite them.
        Enabled
        # Do not.
        Disabled

        # The lower-case word Groq reads.
        def to_wire : String
          case self
          in .enabled?  then "enabled"
          in .disabled? then "disabled"
          end
        end
      end

      # Which sites the built-in web search may read.
      struct SearchSettings
        # Domains never searched.
        getter exclude_domains : Array(String)
        # The only domains searched.
        getter include_domains : Array(String)
        # The country results are boosted for.
        getter country : String?

        def initialize(
          @exclude_domains : Array(String) = [] of String,
          @include_domains : Array(String) = [] of String,
          @country : String? = nil,
        )
        end

        # Never search `domains`.
        def exclude_domains(domains : Array(String)) : self
          self.class.new(domains, @include_domains, @country)
        end

        # Search only `domains`.
        def include_domains(domains : Array(String)) : self
          self.class.new(@exclude_domains, domains, @country)
        end

        # Boost results for `country`.
        def country(country : String) : self
          self.class.new(@exclude_domains, @include_domains, country)
        end

        # The object Groq reads, with the empty lists left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @exclude_domains.empty?
            fields["exclude_domains"] = JSON::Any.new(@exclude_domains.map { |domain| JSON::Any.new(domain) })
          end
          unless @include_domains.empty?
            fields["include_domains"] = JSON::Any.new(@include_domains.map { |domain| JSON::Any.new(domain) })
          end
          if country = @country
            fields["country"] = JSON::Any.new(country)
          end
          JSON::Any.new(fields)
        end
      end

      # Groq's request options, all sent on every route.
      struct GroqOptions
        include Crig::Completion::Options::ExtensionOptions

        # How the reply carries the reasoning; excludes `include_reasoning`. The
        # enum is the provider's own `Groq::ReasoningFormat`, whose wire word is
        # its lower-case name.
        getter reasoning_format : ReasoningFormat?
        # Whether the reply carries the reasoning; excludes `reasoning_format`.
        getter include_reasoning : Bool?
        # Which sites the built-in web search may read.
        getter search_settings : SearchSettings?
        # Whether the reply cites its documents.
        getter citation_options : CitationOptions?

        def initialize(
          @reasoning_format : ReasoningFormat? = nil,
          @include_reasoning : Bool? = nil,
          @search_settings : SearchSettings? = nil,
          @citation_options : CitationOptions? = nil,
        )
        end

        # Groq.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset options left out.
        def sections : Hash(String, JSON::Any)
          shared = {} of String => JSON::Any
          if format = @reasoning_format
            shared["reasoning_format"] = JSON::Any.new(format.to_s.downcase)
          end
          # `false` is a set option ("do not carry the reasoning"), so it is
          # written; only an unset one is left out.
          if carries = @include_reasoning
            shared["include_reasoning"] = JSON::Any.new(carries)
          elsif @include_reasoning == false
            shared["include_reasoning"] = JSON::Any.new(false)
          end
          if settings = @search_settings
            shared["search_settings"] = settings.to_json_value
          end
          if citations = @citation_options
            shared["citation_options"] = JSON::Any.new(citations.to_wire)
          end
          {Crig::Completion::Options::ProviderOptions::SHARED => JSON::Any.new(shared)}
        end

        # Carry the reasoning as `format`, in place of `include_reasoning`.
        def reasoning_format(format : ReasoningFormat) : self
          self.class.new(format, nil, @search_settings, @citation_options)
        end

        # Whether the reply carries the reasoning, in place of
        # `reasoning_format`.
        def include_reasoning(carries : Bool) : self
          self.class.new(nil, carries, @search_settings, @citation_options)
        end

        # Restrict the built-in web search by `settings`.
        def search_settings(settings : SearchSettings) : self
          self.class.new(@reasoning_format, @include_reasoning, settings, @citation_options)
        end

        # Whether the reply cites its documents.
        def citation_options(citations : CitationOptions) : self
          self.class.new(@reasoning_format, @include_reasoning, @search_settings, citations)
        end
      end

      # Groq's reply fields, each nil when the reply lacks it.
      struct GroqExtras
        include Crig::Completion::Options::ReplyExtras

        # Groq's own envelope, such as the request id.
        getter x_groq : JSON::Any?
        # Seconds the request queued.
        getter queue_time : Float64?
        # Seconds spent on the prompt.
        getter prompt_time : Float64?
        # Seconds spent on the completion.
        getter completion_time : Float64?
        # Seconds in all.
        getter total_time : Float64?
        # Usage per model, for compound systems.
        getter usage_breakdown : JSON::Any?
        # The service tier that served the request.
        getter service_tier : String?
        # The built-in tools the model ran.
        getter executed_tools : Array(JSON::Any)?
        # The backend configuration's fingerprint.
        getter system_fingerprint : String?

        def initialize(
          @x_groq : JSON::Any? = nil,
          @queue_time : Float64? = nil,
          @prompt_time : Float64? = nil,
          @completion_time : Float64? = nil,
          @total_time : Float64? = nil,
          @usage_breakdown : JSON::Any? = nil,
          @service_tier : String? = nil,
          @executed_tools : Array(JSON::Any)? = nil,
          @system_fingerprint : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. `api` is not
        # read: Groq's fields sit in the same places on both of its routes. An
        # absent, null or empty-list field is nil; one of the wrong shape is an
        # error, as upstream's `Deserialize` makes it.
        def self.from_reply(api : String, raw : JSON::Any) : self
          new(
            x_groq: Crig::Completion::Options.reply_field(raw, "/x_groq"),
            queue_time: number(raw, "/usage/queue_time"),
            prompt_time: number(raw, "/usage/prompt_time"),
            completion_time: number(raw, "/usage/completion_time"),
            total_time: number(raw, "/usage/total_time"),
            usage_breakdown: Crig::Completion::Options.reply_field(raw, "/usage_breakdown"),
            service_tier: text(raw, "/service_tier"),
            executed_tools: tools(raw, "/choices/0/message/executed_tools"),
            system_fingerprint: text(raw, "/system_fingerprint"),
          )
        end

        private def self.number(raw : JSON::Any, pointer : String) : Float64?
          field = Crig::Completion::Options.reply_field(raw, pointer)
          return unless field
          return field.as_f if field.raw.is_a?(Float64)
          return field.as_i.to_f if field.raw.is_a?(Int64)

          raise JSON::ParseException.new("#{pointer} is a number", 0, 0)
        end

        private def self.text(raw : JSON::Any, pointer : String) : String?
          field = Crig::Completion::Options.reply_field(raw, pointer)
          return unless field
          return field.as_s if field.raw.is_a?(String)

          raise JSON::ParseException.new("#{pointer} is a string", 0, 0)
        end

        private def self.tools(raw : JSON::Any, pointer : String) : Array(JSON::Any)?
          field = Crig::Completion::Options.reply_field(raw, pointer)
          return unless field
          return field.as_a if field.raw.is_a?(Array)

          raise JSON::ParseException.new("#{pointer} is an array", 0, 0)
        end
      end
    end
  end
end
