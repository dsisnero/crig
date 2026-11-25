require "json"
require "./classifier"
require "./frames"
require "../../../wire/document"

module Crig
  module Providers
    module OpenAI
      # The Responses reply a stream of its events adds up to (upstream
      # `providers/openai/responses_api/streaming/document.rs`, v0.44 #2680): a
      # streamed reply's `raw` is the `Response` object a unary reply's body is.
      #
      # The response the latest lifecycle event carries is the document, and a
      # terminal one (`response.completed`, `.incomplete` or `.failed`) is
      # final, with the status its event names. When that response states no
      # `output`, as the ChatGPT backend's terminal does, the output is the items
      # `response.output_item.done` stated, by output index. Fields a lifecycle
      # event states beside its `response` (Copilot's `copilot_usage`) are fields
      # of the document, as the unary body states them. A whole response body, as
      # a WebSocket `response.done` carries, is the document as it stands.
      class ResponsesDocument
        include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

        # The lifecycle events that end a reply, and the status each names. A
        # terminal's own `status` is whatever its event says.
        TERMINAL_STATUS = {
          "response.completed"  => "completed",
          "response.incomplete" => "incomplete",
          "response.failed"     => "failed",
        }

        # The fields a lifecycle event states about the event rather than about
        # the response it carries.
        EVENT_FIELDS = %w[type sequence_number response]

        # The response object stated so far.
        @response : JSON::Any?
        # Whether `@response` is the reply's last word.
        @terminal = false
        # The output items the stream stated, by output index: as added, then as
        # done.
        @items = {} of Int64 => JSON::Any
        # Fields lifecycle events stated beside their `response`, the latest
        # non-null value of each.
        @beside = {} of String => JSON::Any

        # Fold one frame into the document, routing it as the decoder does. A
        # frame that is no known event of this wire is no part of the document;
        # the driver reports what the decoder makes of one.
        def absorb(frame : Crig::HttpClient::WireFrame) : Nil
          routed = ResponsesClassifier.route(frame.as_str)
          case routed.shape
          in .frame?
            absorb_frame(routed.event_type || "", routed.value.as(JSON::Any))
          in .whole?
            # A whole response body is the document, and nothing after a
            # terminal replaces it.
            return if @terminal

            @terminal = true
            @response = routed.value
          in .failure?, .sentinel?, .unrecognized?
            # A reply that failed in band ends with the response so far.
            nil
          end
        end

        # The document the absorbed frames add up to: `null` for a reply that
        # stated no response and finished no item.
        def finish : JSON::Any
          response = @response
          if response.nil?
            return JSON::Any.new(nil) if @items.empty?

            response = JSON::Any.new({
              "object" => JSON::Any.new("response"),
              "output" => JSON::Any.new([] of JSON::Any),
            })
          end
          fields = response.as_h? || return response
          @beside.each do |key, value|
            fields[key] = value unless fields.has_key?(key)
          end
          if !@items.empty? && no_output?(fields)
            fields["output"] = JSON::Any.new(@items.keys.sort!.map { |index| @items[index] })
          end
          JSON::Any.new(fields)
        end

        # One frame of a known type: an item event states an output item, and a
        # lifecycle event states the response.
        private def absorb_frame(kind : String, frame : JSON::Any) : Nil
          case kind
          when "response.output_item.added"
            item(frame, done: false)
          when "response.output_item.done"
            item(frame, done: true)
          else
            lifecycle(kind, frame) if ResponsesFrames.lifecycle_event?(kind)
          end
        end

        # Keep the frame's item at its output index, or after every item so far
        # when it names none. An item added after its index is done keeps the
        # done one.
        private def item(frame : JSON::Any, done : Bool) : Nil
          item = frame["item"]?
          return unless item && item.as_h?

          index = output_index(frame) || next_index
          @items[index] = item if done || !@items.has_key?(index)
        end

        # The index an item event names, from a number or a numeric string
        # (upstream `Lenient::u64`).
        private def output_index(frame : JSON::Any) : Int64?
          value = frame["output_index"]?
          return unless value

          if index = value.as_i?
            index >= 0 ? index.to_i64 : nil
          elsif number = value.as_f?
            number >= 0.0 && number.trunc == number ? number.to_i64 : nil
          elsif text = value.as_s?
            text.strip.to_i64?.try { |digits| digits >= 0 ? digits : nil }
          end
        end

        # The index one past the last item the stream stated.
        private def next_index : Int64
          return 0_i64 if @items.empty?

          @items.keys.max + 1
        end

        # The response a lifecycle event of `kind` carries. A terminal one states
        # its status by its event, whatever its body says.
        private def lifecycle(kind : String, frame : JSON::Any) : Nil
          return if @terminal

          if fields = frame.as_h?
            fields.each do |key, value|
              next if EVENT_FIELDS.includes?(key)
              next if value.raw.nil? && @beside.has_key?(key)

              @beside[key] = value
            end
          end
          response = frame["response"]?.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
          if status = TERMINAL_STATUS[kind]?
            @terminal = true
            response["status"] = JSON::Any.new(status)
          end
          @response = JSON::Any.new(response)
        end

        # Whether a response states no output for the items to fill.
        private def no_output?(fields : Hash(String, JSON::Any)) : Bool
          output = fields["output"]?
          return true if output.nil?

          items = output.as_a?
          items.nil? || items.empty?
        end
      end
    end
  end
end
