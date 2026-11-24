require "./connect_error"
require "./provider_ref"
require "./provider_config"
require "./format"
require "../../catalog/catalog"
require "../../completion/model_ref"

module Crig
  module Providers
    module Registry
      # What `connect` connects to (upstream `providers::registry::ModelSelector`,
      # v0.44 #2750): a catalog entry, or a reference spelled as
      # `Catalog#resolve` reads one (`anthropic/claude-opus-5-5`,
      # `deepseek:deepseek-chat`).
      struct ModelSelector
        enum Kind
          # A catalog entry: its provider and id.
          Spec
          # `vendor/model` or `vendor[/format]:model`.
          Reference
        end

        getter kind : Kind
        # The catalog entry a `Spec` selector names.
        getter spec_value : Crig::Catalog::ModelSpec?
        # The text a `Reference` selector names.
        getter reference : String?

        private def initialize(
          @kind : Kind,
          @spec_value : Crig::Catalog::ModelSpec? = nil,
          @reference : String? = nil,
        )
        end

        # A catalog entry.
        def self.spec(spec : Crig::Catalog::ModelSpec) : self
          new(Kind::Spec, spec_value: spec)
        end

        # `vendor/model` or `vendor[/format]:model`. The first form names a
        # vendor served over two formats by its first registered selection.
        def self.reference(text : String) : self
          new(Kind::Reference, reference: text)
        end

        # A model label a runtime resolves (`ModelRef`), read as a reference.
        def self.reference(reference : Crig::Completion::ModelRef) : self
          new(Kind::Reference, reference: reference.as_str)
        end

        # The registered reference this selector names. A catalog-only provider
        # is a `ConnectError` naming the companion crate that serves it, an
        # unresolvable selection carries its `RefError`, and text that names no
        # model is malformed.
        def provider_ref : ProviderRef
          case @kind
          in .spec?
            spec = @spec_value || raise "a spec selector names its spec"
            finish(spec.provider, spec.id)
          in .reference?
            reference = @reference || raise "a reference selector names its reference"
            split = Crig::Catalog::Catalog.split_reference(reference)
            raise ConnectError.malformed(reference) unless split

            vendor, model = split
            selection = ProviderId.catalog(vendor)
            if selection && !selection.registered?
              # A catalog-only provider is named here and refused by `finish`.
              finish(selection, model)
            elsif ModelSelector.selection_grammar(reference)
              parsed_reference(reference)
            else
              id = selection
              raise ConnectError.from(RefError.from(SelectionError.unknown(vendor))) unless id

              finish(id, model)
            end
          end
        end

        # A parsed reference, with its `RefError` carried as a connect failure.
        private def parsed_reference(reference : String) : ProviderRef
          ProviderRef.parse(reference)
        rescue error : RefError
          raise ConnectError.from(error)
        end

        # The reference `id`'s `model` builds, or the catalog-only refusal.
        private def finish(id : ProviderId, model : String) : ProviderRef
          if served_by = id.served_by
            raise ConnectError.catalog_only(id.vendor, served_by)
          end

          ProviderRef.registered(id, model)
        rescue error : RefError
          raise ConnectError.from(error)
        end

        # Whether `reference` is `vendor[/format]:model` rather than
        # `vendor/model`.
        def self.selection_grammar(reference : String) : Bool
          colon = reference.index(':')
          return false unless colon

          selection = reference[0, colon]
          slash = selection.index('/')
          return true unless slash

          !Format.named(selection[(slash + 1)..]).nil?
        end
      end
    end
  end
end
