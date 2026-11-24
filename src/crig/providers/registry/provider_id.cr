require "./format"
require "./selection_error"
require "./catalog_only"
require "../gemini"
require "../openai/wire/dialects"

module Crig
  module Providers
    module Registry
      # A validated vendor and protocol-family pair from this build's dialect
      # tables (upstream `providers::registry::ProviderId`, #2538), or a
      # catalog-only provider the registry cannot configure. Construction and
      # deserialization reject unregistered pairs; only `.catalog` and the model
      # catalog produce a catalog-only id, which has no format and no preset.
      # Equality and hashing use the pair, never the dialect's payload, so two
      # ids naming the same selection are the same id; display emits
      # `vendor/format`, or the vendor alone for a catalog-only id.
      struct ProviderId
        include Comparable(ProviderId)

        # What an id names (upstream `providers::registry::Kind`). The variant is
        # the id's own tag, read through `#registered?`; upstream's `Kind` is
        # private too, so this is not a second door.
        enum Kind
          # A selection the registry configures.
          Registered
          # A provider only the model catalog names.
          CatalogOnly
        end

        # The protocol family, or nil for a catalog-only provider, which the
        # registry cannot configure.
        getter format : Format?
        # The vendor, spelled as the provider's own descriptor name.
        getter vendor : String
        @kind : Kind
        @openai : Crig::Providers::OpenAI::Wire::Dialect?
        @anthropic : Crig::Providers::Anthropic::Wire::Dialect?
        @catalog_only : CatalogOnly?

        private def initialize(
          @kind : Kind,
          @format : Format?,
          @vendor : String,
          @openai : Crig::Providers::OpenAI::Wire::Dialect? = nil,
          @anthropic : Crig::Providers::Anthropic::Wire::Dialect? = nil,
          @catalog_only : CatalogOnly? = nil,
        )
        end

        # Every selection this build registers: one per OpenAI-shaped dialect,
        # one per Messages-format dialect, and Gemini. Catalog-only providers
        # are not selections.
        def self.all : Array(self)
          selections = [] of self
          Crig::Providers::OpenAI::Wire::Dialects.all.each do |dialect|
            selections << new(Kind::Registered, Format::OpenAi, dialect.name, openai: dialect)
          end
          Crig::Providers::Anthropic::Wire::Dialects.all.each do |dialect|
            selections << new(Kind::Registered, Format::Anthropic, dialect.name, anthropic: dialect)
          end
          selections << new(Kind::Registered, Format::Gemini, Crig::Providers::Gemini::PROVIDER_NAME)
          selections
        end

        # The selection `vendor` names in `format`, or nil when this build
        # registers no such pair.
        def self.new(vendor : String, format : Format) : self?
          case format
          in .open_ai?
            dialect = Crig::Providers::OpenAI::Wire::Dialects.by_name(vendor)
            dialect.try { |found| new(Kind::Registered, format, vendor, openai: found) }
          in .anthropic?
            dialect = Crig::Providers::Anthropic::Wire::Dialects.by_name(vendor)
            dialect.try { |found| new(Kind::Registered, format, vendor, anthropic: found) }
          in .gemini?
            new(Kind::Registered, format, vendor) if vendor == Crig::Providers::Gemini::PROVIDER_NAME
          end
        end

        # The id the model catalog files `vendor`'s models under: its first
        # registered selection, or a catalog-only id for a provider the registry
        # cannot configure (`aws_bedrock`, `vertexai`, `gemini-grpc`, `candle`,
        # `voyageai`). Nil for a vendor this build does not know.
        def self.catalog(vendor : String) : self?
          registered = vendor_selections(vendor).first?
          return registered if registered

          CatalogOnly.find(vendor).try do |provider|
            new(Kind::CatalogOnly, nil, provider.vendor, catalog_only: provider)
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
        # each of which this resolver accepts. A catalog-only provider is not a
        # selection, so it does not resolve.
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

        # Whether the registry can configure this provider. A catalog-only
        # provider is served by its companion crate instead.
        def registered? : Bool
          @kind.registered?
        end

        # Where a catalog-only provider's models are served from, or nil for a
        # registered selection. The connect door refuses a catalog-only
        # reference by this name (Phase 3's slice 4).
        def served_by : String?
          @catalog_only.try(&.home)
        end

        # Environment variable named by the registered credential
        # configuration, or nil for a catalog-only provider, whose companion
        # crate reads its own credentials.
        def api_key_env : String?
          case @format
          in Format::OpenAi
            dialect = @openai || raise "unregistered selection #{self}"
            dialect.api_key_env
          in Format::Anthropic
            dialect = @anthropic || raise "unregistered selection #{self}"
            dialect.api_key_env
          in Format::Gemini
            Crig::Providers::Gemini::API_KEY_ENV
          in nil
            nil
          end
        end

        # Whether this selection needs a credential at all.
        #
        # A local `llama-server` authenticates optionally, so naming its
        # variable is a hint rather than a requirement.
        def requires_credential? : Bool
          if provider = @catalog_only
            return provider.credential?
          end

          case @format
          in Format::OpenAi
            dialect = @openai || raise "unregistered selection #{self}"
            !dialect.quirks.auth.optional_bearer?
          in Format::Anthropic, Format::Gemini
            true
          in nil
            raise "unregistered selection #{self}"
          end
        end

        # This selection's preset, configured with `api_key`, or nil for a
        # catalog-only provider, which the registry cannot configure.
        def config(api_key : String | Crig::Wire::Secret) : ProviderConfig?
          return unless registered?

          ProviderConfig.for(self, api_key)
        end

        def to_s(io : IO) : Nil
          if format = @format
            io << @vendor << '/' << format.as_str
          else
            io << @vendor
          end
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
        # pair this build registers; a catalog-only provider is stored as its
        # vendor name, so a catalog id reads back.
        def self.new(pull : JSON::PullParser) : self
          text = pull.read_string
          begin
            resolve(text)
          rescue error : SelectionError
            if (id = catalog(text)) && !id.registered?
              return id
            end

            raise JSON::ParseException.new(
              error.message || "unregistered selection", pull.location[0], pull.location[1]
            )
          end
        end
      end
    end
  end
end
