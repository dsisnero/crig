require "./indexed_writer_fixture"

# Test equivalent of upstream driver::decode_with: run one writer program,
# ending only on success so decoder failures leave their prefix untouched.
class IndexedWriterDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, Int32, Int32, IndexedWriterFixture::Writer)
  def initialize(&@write : IndexedWriterFixture::Writer -> Nil)
  end

  def classify(frame : Int32) : Crig::Wire::WireEvent(Int32)
    Crig::Wire::WireEvent(Int32).known(frame)
  end

  def decode(event : Int32, writer : IndexedWriterFixture::Writer) : Crig::Wire::Flow
    @write.call(writer)
    writer.end(Crig::Operation::Finish.new)
  end
end
