require "./ref_error"

module Crig
  module Providers
    module Registry
      # Why `connect` built no model (upstream `providers::registry::ConnectError`,
      # v0.44 #2750). One exception carries the kind and the fields that kind
      # states, because Crystal has no payload-carrying enum variants.
      class ConnectError < Exception
        enum Kind
          # The reference names no model.
          Malformed
          # The provider is one only the catalog knows; a companion crate serves
          # its models.
          CatalogOnly
          # The reference did not resolve to a registered selection.
          Reference
        end

        getter kind : Kind
        # What was given, when the failure is about a reference's shape.
        getter reference : String?
        # The provider's vendor name.
        getter vendor : String?
        # Where a catalog-only provider's models are served from.
        getter served_by : String?
        # The reference failure, when the reference did not resolve.
        getter error : RefError?

        private def initialize(
          @kind : Kind,
          @reference : String? = nil,
          @vendor : String? = nil,
          @served_by : String? = nil,
          @error : RefError? = nil,
          message : String = "",
        )
          super(message)
        end

        def self.malformed(reference : String) : self
          new(
            Kind::Malformed,
            reference: reference,
            message: "`#{reference}` names no model: expected `vendor/model` or " \
                     "`vendor[/format]:model`",
          )
        end

        def self.catalog_only(vendor : String, served_by : String) : self
          new(
            Kind::CatalogOnly,
            vendor: vendor,
            served_by: served_by,
            message: "the registry cannot connect to `#{vendor}`: its models are served by " \
                     "#{served_by}",
          )
        end

        def self.from(error : RefError) : self
          new(Kind::Reference, error: error, message: error.message || "the reference did not resolve")
        end
      end
    end
  end
end
