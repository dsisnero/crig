require "../completion"

module Crig
  module Operation
    # How a closed reasoning part ends (upstream `operation::Seal`, #2538):
    # its provider id, a signature, or the provider's whole restatement of
    # it, which supersedes the fragments.
    struct Seal
      getter id : String?
      getter signature : String?
      getter restated : Crig::Completion::Reasoning?

      def initialize(
        @id : String? = nil,
        @signature : String? = nil,
        @restated : Crig::Completion::Reasoning? = nil,
      )
      end
    end
  end
end
