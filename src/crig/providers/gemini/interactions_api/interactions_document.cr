require "json"
require "./interactions_frame"
require "./interactions_event"
require "../../../json_utils"
require "../../../operation/completion"
require "../../../wire/document"

module Crig
  module Providers
    module Gemini
      module Interactions
        # The interaction resource a stream of Interactions events adds up to
        # (upstream `providers/gemini/interactions_api/streaming/document.rs`): a
        # streamed reply's `raw` is the resource a unary reply's body is, its
        # `steps` included, which `interaction.completed` leaves out.
        #
        # `interaction.created`, `interaction.status_update` and
        # `interaction.completed` set the resource's fields: a non-null value
        # replaces, and `null` only fills an absent one. The steps are rebuilt by
        # index as the stream folds them: `step.start` states a step, a `text` or
        # `text_annotation_delta` delta extends a model output's last text item
        # and any other content delta is an item of its own, a text
        # `thought_summary` extends the summary's last text item,
        # `arguments_delta` fragments become the call's `arguments` at
        # `step.stop`, and any other delta merges into its step. A step the
        # completed interaction states itself wins. A whole interaction frame is
        # the document as sent, and a reply that stated neither is `null`.
        #
        # It routes by shape alone (`InteractionsFrame.route`), as upstream's
        # classifier does, so a delta kind the wire's typed vocabulary does not
        # model yet is still part of the document.
        class InteractionsDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # The resource's fields so far.
          @document = {} of String => JSON::Any
          # The steps the stream stated, by index.
          @steps = {} of Int32 => JSON::Any
          # The argument JSON each call step streamed so far.
          @arguments = {} of Int32 => String
          # The whole interaction a frame stated, when one did.
          @whole : JSON::Any?

          # Fold one frame into the document, by the shape the wire routes it as.
          # A frame of no shape this wire knows adds nothing; the driver reports
          # what the decoder makes of one.
          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            routed = InteractionsFrame.route(frame.as_str)
            case routed.shape
            in .whole?
              # A whole interaction is the document as sent.
              @whole = routed.value
            in .event?
              if fields = routed.value
                absorb_event(fields)
              end
            in .unrecognized?
              nil
            end
          end

          # The document the absorbed frames add up to: `null` for a reply that
          # stated no resource. The rebuilt steps join it unless the resource
          # stated its own.
          def finish : JSON::Any
            if whole = @whole
              return whole
            end
            if !@steps.empty? && !@document.has_key?("steps")
              @document["steps"] = JSON::Any.new(
                @steps.keys.sort!.map { |index| @steps[index] },
              )
            end
            @document.empty? ? JSON::Any.new(nil) : JSON::Any.new(@document)
          end

          # One event: a lifecycle sets the resource's fields, a step opens,
          # grows or stops.
          private def absorb_event(fields : JSON::Any) : Nil
            object = fields.as_h? || return
            case object["event_type"]?.try(&.as_s?) || ""
            when "interaction.created", "interaction.completed"
              if interaction = object["interaction"]?.try(&.as_h?)
                set_fields(interaction)
              end
            when "interaction.status_update"
              if status = object["status"]?
                set_fields({"status" => status})
              end
            when "step.start", "step.delta", "step.stop"
              absorb_step(object, object["index"]?.try(&.as_i?).try(&.to_i32))
            end
          end

          # One step event, at the wire index it names.
          private def absorb_step(object : Hash(String, JSON::Any), index : Int32?) : Nil
            return unless index

            case object["event_type"]?.try(&.as_s?)
            when "step.start"
              if step = object["step"]?
                @steps[index] = step if step.as_h?
              end
            when "step.delta"
              if delta = object["delta"]?.try(&.as_h?)
                absorb_delta(index, delta)
              end
            when "step.stop"
              finish_step(index)
            end
          end

          # Set the resource fields `interaction` states: a non-null value
          # replaces, and `null` only fills an absent field. A `steps` list that
          # states none (a terminal leaves it empty) states nothing either, so
          # the rebuilt steps stand.
          private def set_fields(interaction : Hash(String, JSON::Any)) : Nil
            interaction.each do |key, value|
              if key == "steps"
                stated = value.as_a?
                next if stated.nil? || stated.empty?
              end
              @document[key] = value if !value.raw.nil? || !@document.has_key?(key)
            end
          end

          # Apply one delta to the step at `index`.
          # ameba:disable Metrics/CyclomaticComplexity
          private def absorb_delta(index : Int32, delta : Hash(String, JSON::Any)) : Nil
            kind = delta["type"]?.try(&.as_s?) || ""
            step = open_step(index, kind)
            own = step["type"]?.try(&.as_s?) || ""
            if own == "model_output"
              content = list(step, "content")
              last = content.last?
              if last && (kind == "text" || kind == "text_annotation_delta") && text_item?(last)
                # A fragment of the item already there.
                delta.delete("type")
                content[content.size - 1] = Crig::Operation::Completion.merge(last, delta)
              else
                content << JSON::Any.new(delta)
              end
            elsif own == "thought" && kind == "thought_summary"
              summary = list(step, "summary")
              content = delta["content"]? || JSON::Any.new(nil)
              fields = content.as_h?
              last = summary.last?
              if last && text_item?(last) && fields && fields["type"]?.try(&.as_s?) == "text"
                # A summary text continues the item already there.
                summary[summary.size - 1] = Crig::Operation::Completion.merge(last, fields)
              else
                summary << content
              end
            elsif own == "function_call" && kind == "arguments_delta"
              @arguments[index] = (@arguments[index]? || "") + fragment(delta["arguments"]?)
            elsif own == kind
              # A delta that restates its step replaces the fields it names.
              step.merge!(delta)
            else
              @steps[index] = Crig::Operation::Completion.merge(JSON::Any.new(step), delta)
            end
          end

          # ameba:enable Metrics/CyclomaticComplexity

          # The step at `index`, opened as the kind `delta` implies when no
          # `step.start` stated it.
          private def open_step(index : Int32, kind : String) : Hash(String, JSON::Any)
            if step = @steps[index]?.try(&.as_h?)
              return step
            end
            opened = {"type" => JSON::Any.new(step_kind(kind))}
            @steps[index] = JSON::Any.new(opened)
            opened
          end

          # The step kind a delta of `kind` implies.
          private def step_kind(kind : String) : String
            case kind
            when "text", "text_annotation_delta", "image", "audio", "document", "video"
              "model_output"
            when "thought_summary", "thought_signature" then "thought"
            when "arguments_delta"                      then "function_call"
            else                                             kind
            end
          end

          # The step at `index` is complete: its streamed arguments, when they
          # parse, supersede the ones its start announced.
          private def finish_step(index : Int32) : Nil
            arguments = @arguments.delete(index)
            return if arguments.nil? || arguments.empty?

            step = @steps[index]?.try(&.as_h?) || return
            parsed =
              begin
                Crig::JSONUtils.parse_tool_arguments(arguments)
              rescue JSON::ParseException
                return
              end
            step["arguments"] = parsed
          end

          # The list at `key` of `step`, made empty when it is absent or not a
          # list.
          private def list(step : Hash(String, JSON::Any), key : String) : Array(JSON::Any)
            items = step[key]?.try(&.as_a?)
            unless items
              items = [] of JSON::Any
              step[key] = JSON::Any.new(items)
            end
            items
          end

          # An argument fragment as its text: a string is its own, a stated
          # non-string is its JSON, and `null` or an absent fragment is none.
          private def fragment(value : JSON::Any?) : String
            return "" unless value
            return "" if value.raw.nil?

            value.as_s? || value.to_json
          end

          private def text_item?(item : JSON::Any) : Bool
            item.as_h?.try(&.["type"]?.try(&.as_s?)) == "text"
          end
        end
      end
    end
  end
end
