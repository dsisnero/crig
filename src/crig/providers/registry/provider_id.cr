require "./format"
require "./selection_error"
require "../gemini"
require "../openai/wire/dialects"

module Crig
  module Providers
    module Registry
      # A validated vendor and protocol-family pair from this build's dialect
      # tables (upstream `providers::registry::ProviderId`, #2538).
      # Construction and deserialization reject unregistered pairs; equality and
      # hashing use the pair, never the dialect's payload, so two ids naming the
      # same selection are the same id.
      struct ProviderId
        include Comparable(ProviderId)

        # Which table the selection came from, and the dialect it names there.
        getter format : Format
        # The vendor, spelled as the provider's own descriptor name.
        getter vendor : String
        @openai : Crig::Providers::OpenAI::Wire::Dialect?
        @anthropic : Crig::Providers::Anthropic::Wire::Dialect?

        private def initialize(
          @format : Format,
          @vendor : String,
          @openai : Crig::Providers::OpenAI::Wire::Dialect? = nil,
          @anthropic : Crig::Providers::Anthropic::Wire::Dialect? = nil,
        )
        end

        # Every selection this build registers: one per OpenAI-shaped dialect,
        # one per Messages-format dialect, and Gemini.
        def self.all : Array(self)
          selections = [] of self
          Crig::Providers::OpenAI::Wire::Dialects.all.each do |dialect|
            selections << new(Format::OpenAi, dialect.name, openai: dialect)
          end
          Crig::Providers::Anthropic::Wire::Dialects.all.each do |dialect|
            selections << new(Format::Anthropic, dialect.name, anthropic: dialect)
          end
          selections << new(Format::Gemini, Crig::Providers::Gemini::PROVIDER_NAME)
          selections
        end

        # The selection `vendor` names in `format`, or nil when this build
        # registers no such pair.
        def self.new(vendor : String, format : Format) : self?
          case format
          in .open_ai?
            dialect = Crig::Providers::OpenAI::Wire::Dialects.by_name(vendor)
            dialect.try { |found| new(format, vendor, openai: found) }
          in .anthropic?
            dialect = Crig::Providers::Anthropic::Wire::Dialects.by_name(vendor)
            dialect.try { |found| new(format, vendor, anthropic: found) }
          in .gemini?
            new(format, vendor) if vendor == Crig::Providers::Gemini::PROVIDER_NAME
          end
        end

        # Every selection registered for `vendor`, in registration order.
        def self.vendor_selections(vendor : String) : Array(self)
          all.select { |selection| selection.vendor == vendor }
        end

        # Resolve `vendor` or `vendor/format`.
        #
        # A bare vendor is accepted only when this build registers exactly one
        # family for it; otherwise the error names the qualified alternatives,
        # each of which this resolver accepts.
        def self.resolve(selection : String) : self
          parts = selection.split('/')
          return raise SelectionError.malformed(selection) if parts.size > 2

          vendor = parts.first
          format_name = parts.size == 2 ? parts[1] : nil
          return raise SelectionError.malformed(selection) if vendor.empty?

          unless format_name
            registered = vendor_selections(vendor)
            raise SelectionError.unknown(vendor) if registered.empty?

            return registered.first if registered.size == 1

            return raise SelectionError.ambiguous(vendor, alternatives(vendor))
          end

          format = Format.named(format_name)
          raise SelectionError.unknown_format(format_name) unless format

          new(vendor, format) || begin
            listed = alternatives(vendor)
            if listed.empty?
              raise SelectionError.unknown(vendor)
            else
              raise SelectionError.unregistered(vendor, format, listed)
            end
          end
        end

        # The qualified spellings registered for `vendor`, in registration
        # order.
        def self.alternatives(vendor : String) : Array(String)
          vendor_selections(vendor).map(&.to_s)
        end

        # Environment variable named by the registered credential
        # configuration.
        def api_key_env : String
          case format
          in .open_ai?
            dialect = @openai
            return dialect.api_key_env if dialect
          in .anthropic?
            dialect = @anthropic
            return dialect.api_key_env if dialect
          in .gemini?
            return Crig::Providers::Gemini::API_KEY_ENV
          end

          raise "unregistered selection #{to_s}"
        end

        # Whether this selection needs a credential at all.
        #
        # A local `llama-server` authenticates optionally, so naming its
        # variable is a hint rather than a requirement.
        def requires_credential? : Bool
          case format
          in .open_ai?
            dialect = @openai || raise "unregistered selection #{to_s}"
            !dialect.quirks.auth.optional_bearer?
          in .anthropic?, .gemini?
            true
          end
        end

        # This selection's preset, configured with `api_key`.
        def config(api_key : String | Crig::Wire::Secret) : ProviderConfig
          ProviderConfig.for(self, api_key)
        end

        def to_s(io : IO) : Nil
          io << @vendor << '/' << @format.as_str
        end

        def ==(other : self) : Bool
          @vendor == other.vendor && @format == other.format
        end

        def hash(hasher)
          @vendor.hash(hasher)
          @format.hash(hasher)
        end

        def <=>(other : self) : Int32
          to_s <=> other.to_s
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_s)
        end

        # A stored selection is its own qualified spelling, which must name a
        # pair this build registers.
        def self.new(pull : JSON::PullParser) : self
          text = pull.read_string
          resolve(text)
        rescue error : SelectionError
          raise JSON::ParseException.new(error.message || "unregistered selection", pull.location[0], pull.location[1])
        end
      end
    end
  end
end
