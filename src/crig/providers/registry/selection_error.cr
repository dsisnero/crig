require "./format"

module Crig
  module Providers
    module Registry
      # Why a provider selection did not resolve (upstream
      # `providers::registry::SelectionError`, #2538). One exception carries
      # the kind and the fields that kind states, because Crystal has no
      # payload-carrying enum variants.
      class SelectionError < Exception
        enum Kind
          # No registered provider goes by this vendor name.
          Unknown
          # The vendor is registered, but not for this protocol family.
          Unregistered
          # A bare vendor with more than one registered family.
          Ambiguous
          # The family is not one this build knows.
          UnknownFormat
          # Not `vendor` or `vendor/format` at all.
          Malformed
        end

        getter kind : Kind
        # The vendor named, when the failure is about one.
        getter vendor : String?
        # The family named or registered, spelled as the tables spell it.
        getter format : String?
        # The vendor's registered selections, canonically spelled.
        getter alternatives : Array(String)

        private def initialize(
          @kind : Kind,
          @vendor : String? = nil,
          @format : String? = nil,
          @alternatives : Array(String) = [] of String,
          message : String = "",
        )
          super(message)
        end

        # No registered provider goes by `vendor`.
        def self.unknown(vendor : String) : self
          new(Kind::Unknown, vendor: vendor, message: "no registered provider is named `#{vendor}`")
        end

        # `vendor` is registered, but not for `format`.
        def self.unregistered(vendor : String, format : Format, alternatives : Array(String)) : self
          new(
            Kind::Unregistered,
            vendor: vendor,
            format: format.as_str,
            alternatives: alternatives,
            message: "`#{vendor}` speaks no #{format.as_str} endpoint in this build " \
                     "(it speaks #{alternatives.join(", ")})",
          )
        end

        # `vendor` alone names more than one registered family.
        def self.ambiguous(vendor : String, alternatives : Array(String)) : self
          new(
            Kind::Ambiguous,
            vendor: vendor,
            alternatives: alternatives,
            message: "`#{vendor}` names more than one registered selection: " \
                     "name one of #{alternatives.join(", ")}",
          )
        end

        # `format` is not a family this build knows.
        def self.unknown_format(format : String) : self
          new(
            Kind::UnknownFormat,
            format: format,
            message: "`#{format}` is not a protocol family (#{Format.names})",
          )
        end

        # `selection` is not `vendor` or `vendor/format` at all.
        def self.malformed(selection : String) : self
          new(
            Kind::Malformed,
            message: "`#{selection}` is not a provider selection: " \
                     "expected `vendor` or `vendor/format`",
          )
        end
      end
    end
  end
end
