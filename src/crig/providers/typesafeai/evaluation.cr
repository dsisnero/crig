require "json"
require "../../wire/operation"
require "../../wire/call"
require "../../operation/stamped"
require "./response"

module Crig
  module Providers
    module Typesafeai
      # One batch of independent questions about one state (upstream
      # `rig-typesafeai/src/wire.rs::Evaluation`, #2550): the request is the
      # state and the questions, and the reply is one whole document.
      class Evaluation < Crig::Wire::Operation
        alias Request = Crig::Providers::Typesafeai::Request
        alias Event = Crig::Wire::Infallible
        alias End = Crig::Providers::Typesafeai::Response
        alias Response = Crig::Providers::Typesafeai::Response

        # The fold is the stamped whole answer: the transport request id and the
        # reply document reach the response.
        alias Fold = Crig::Operation::Stamped(Evaluation)

        def fold(_request : Request, _call : Crig::Wire::Call) : Fold
          Fold.new
        end
      end
    end
  end
end
