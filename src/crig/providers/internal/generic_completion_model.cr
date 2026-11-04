module Crig
  module Providers
    module Internal
      module GenericCompletionModel
        def self.send_completion_request(
          client,
          path : String,
          body : String,
          provider_name : String,
          model : String,
          preamble : String?,
          request_id_header : String? = nil,
          &
        )
          span = Crig::Span.chat_span(provider_name, model, preamble, nil)

          response = client.post_json(path, body)
          text = response.body
          if response.status_code >= 400
            # The reply is preserved as the unified failure (upstream
            # `ProviderError::ProviderResponse`): status, body and headers
            # survive, and the request id the transport captured is filled in
            # when the adapter named its header.
            error = Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_response_headers(response.headers)
            if request_id_header
              error = error.with_provider_request_id(response.headers[request_id_header]?)
            end
            raise error
          end

          parsed = JSON.parse(text)
          result = yield parsed
          result = result.with_transport_metadata(response.headers, text, parsed)

          if raw_response = result.raw_response
            span.record_response_metadata(raw_response) if raw_response.responds_to?(:get_response_id)
            span.record_token_usage(result.usage) if result.usage.responds_to?(:token_usage)
          end
          span.end_span
          result
        end

        def self.send_streaming_request(
          client,
          path : String,
          body : String,
          provider_name : String,
          model : String,
          preamble : String?,
          additional_headers : Hash(String, String) = {} of String => String,
          request_id_header : String? = nil,
          &
        )
          all_headers = additional_headers.merge({"Accept" => "text/event-stream"})

          response = client.post_json(path, body, all_headers)
          text = response.body
          if response.status_code >= 400
            # The reply is preserved as the unified failure (upstream
            # `ProviderError::ProviderResponse`): status, body and headers
            # survive, and the request id the transport captured is filled in
            # when the adapter named its header.
            error = Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_response_headers(response.headers)
            if request_id_header
              error = error.with_provider_request_id(response.headers[request_id_header]?)
            end
            raise error
          end

          yield text
        end
      end
    end
  end
end
