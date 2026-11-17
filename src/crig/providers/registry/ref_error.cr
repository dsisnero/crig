require "./selection_error"

module Crig
  module Providers
    module Registry
      # Why a provider reference did not build (upstream
      # `providers::registry::RefError`, #2419).
      class RefError < Exception
        enum Kind
          # A constructor or structured reference supplied an empty model.
          EmptyModel
          # No model identifier after the selection.
          NoModel
          # The selection did not resolve.
          Selection
        end

        getter kind : Kind
        # The selection failure, when the reference's selection did not resolve.
        getter selection : SelectionError?
        # What was given, for a reference with no model in it.
        getter reference : String?

        private def initialize(
          @kind : Kind,
          @selection : SelectionError? = nil,
          @reference : String? = nil,
          message : String = "",
        )
          super(message)
        end

        def self.empty_model : self
          new(Kind::EmptyModel, message: "model identifier must not be empty")
        end

        def self.no_model(reference : String) : self
          new(
            Kind::NoModel,
            reference: reference,
            message: "`#{reference}` names no model: expected `vendor[/format]:model`",
          )
        end

        def self.from(selection : SelectionError) : self
          new(Kind::Selection, selection: selection, message: selection.message || "selection did not resolve")
        end
      end
    end
  end
end
