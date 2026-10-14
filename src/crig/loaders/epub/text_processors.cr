require "xml"

module Crig
  module Loaders
    module Epub
      module TextProcessor
        abstract def process(text : String) : String
      end

      class XmlProcessingError < Exception
        enum Kind
          Xml
          Encoding
          Utf8
        end

        getter kind : Kind

        def initialize(@kind : Kind, message : String)
          super(message)
        end

        def self.xml(error : Exception) : self
          new(Kind::Xml, "XML parsing error: #{error.message || error.class.name}")
        end

        def self.encoding(error : Exception) : self
          new(Kind::Encoding, "Failed to unescape XML entity: #{error.message || error.class.name}")
        end

        def self.utf8(error : Exception) : self
          new(Kind::Utf8, "Invalid UTF-8 sequence: #{error.message || error.class.name}")
        end
      end

      struct RawTextProcessor
        include TextProcessor

        def self.process(text : String) : String
          new.process(text)
        end

        def process(text : String) : String
          text
        end
      end

      struct StripXmlProcessor
        include TextProcessor

        def self.process(text : String) : String
          new.process(text)
        end

        def process(text : String) : String
          # quick-xml reads fragments (bare text, several roots); libxml2 wants
          # a single root, so wrap the fragment and drop any XML declaration
          # that would be illegal inside it (upstream #2561).
          fragment = text.strip.sub(/\A<\?xml[^>]*\?>/, "")
          # libxml2 coalesces adjacent CDATA sections into one node; quick-xml
          # emits them separately and joins them with a space. A whitespace
          # text node between them keeps the two sections distinct, and the
          # whitespace itself is dropped as blank while text adjacency is
          # preserved (upstream #2561).
          fragment = fragment.gsub("]]><![CDATA[", "]]> <![CDATA[")
          reader = XML::Reader.new("<crig-fragment>#{fragment}</crig-fragment>")
          result = String.build do |io|
            last_was_text = false

            while reader.read
              case reader.node_type
              when XML::Reader::Type::TEXT, XML::Reader::Type::CDATA,
                   XML::Reader::Type::SIGNIFICANT_WHITESPACE
                text = reader.value
                next if text.strip.empty?

                io << ' ' if last_was_text
                io << text
                last_was_text = true
              else
                last_was_text = false
              end
            end
          end

          unless reader.errors.empty?
            raise XmlProcessingError.xml(reader.errors.first)
          end

          result
        rescue ex : XML::Error
          raise XmlProcessingError.xml(ex)
        end
      end
    end
  end
end
