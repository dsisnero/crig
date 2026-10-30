# How a dialect addresses its model (upstream
# `providers::openai::wire::Routing`).
#
# Most services resolve the completion path under the base URL and take the
# model in the body. Azure's dialect instead puts the *deployment* in the URL
# and versions the endpoint with an `api-version` query parameter, so the
# encoder has to build a different target for it.
module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          enum Routing
            # Resolve the endpoint under the base URL and send the model in
            # the body.
            Path
            # Azure: the model is a *deployment* in the URL
            # (`{endpoint}/openai/deployments/{deployment}{path}?api-version=…`).
            AzureDeployment
          end
        end
      end
    end
  end
end
