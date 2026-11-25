require "json"
require "./decoder"
require "../http_client/framing"

module Crig
  module Wire
    # The decoder of a reply that is one JSON document (upstream `wire::Json`,
    # #2613): the document is the operation's end. The reply's `raw` is the
    # driver's to record (the transport's whole body), never the decoder's.
    #
    # `EndT` is the operation's end type; it must decode from JSON
    # (`JSON::Serializable`) and need not be the response type, which the fold
    # decides.
    class Json(Op, EndT, OutT) < Decoder(Op, Tuple(EndT, JSON::Any), HttpClient::WireFrame, OutT)
      def classify(frame : HttpClient::WireFrame) : WireEvent(Tuple(EndT, JSON::Any))
        # Read from the text, so an end holding raw JSON can borrow it.
        text = frame.as_str
        document = begin
          JSON.parse(text)
        rescue error : JSON::ParseException
          return WireEvent(Tuple(EndT, JSON::Any)).corrupt(error)
        end
        end_value = begin
          EndT.from_json(text)
        rescue error : JSON::ParseException
          return WireEvent(Tuple(EndT, JSON::Any)).corrupt(error)
        end
        WireEvent(Tuple(EndT, JSON::Any)).known({end_value, document})
      end

      def decode(event : Tuple(EndT, JSON::Any), writer : OutT) : Flow
        end_value, _document = event
        writer.end(end_value)
      end
    end
  end
end
