module Garnet::Reflect
  # Streaming little-endian binary writer with varint, zigzag, quantization,
  # and smallest-three quaternion packing. Wraps any `IO` (defaults to an
  # `IO::Memory` whose slice can be read zero-copy via `#to_slice`).
  class BinaryWriter
    getter io : IO

    def initialize(@io : IO = IO::Memory.new)
    end

    def to_slice : Bytes
      case target = @io
      when IO::Memory then target.to_slice
      else                 raise Error.new("BinaryWriter#to_slice requires IO::Memory")
      end
    end

    def reset : self
      if target = @io.as?(IO::Memory)
        target.clear
      end
      self
    end

    def write_bool(value : Bool) : Nil
      @io.write_byte(value ? 1_u8 : 0_u8)
    end

    def write_u8(value : UInt8) : Nil
      @io.write_byte(value)
    end

    def write_i8(value : Int8) : Nil
      @io.write_byte(value.to_u8!)
    end

    def write_u16(value : UInt16) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_i16(value : Int16) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_u32(value : UInt32) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_i32(value : Int32) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_u64(value : UInt64) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_i64(value : Int64) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_f32(value : Float32) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    def write_f64(value : Float64) : Nil
      @io.write_bytes(value, IO::ByteFormat::LittleEndian)
    end

    # Unsigned LEB128 variable-length integer.
    def write_varuint(value : UInt64) : Nil
      remaining = value
      loop do
        byte = (remaining & 0x7F_u64).to_u8
        remaining >>= 7
        if remaining == 0_u64
          @io.write_byte(byte)
          break
        end
        @io.write_byte(byte | 0x80_u8)
      end
    end

    # Signed ZigZag + LEB128 variable-length integer.
    def write_varint(value : Int64) : Nil
      zigzag = ((value << 1) ^ (value >> 63)).to_u64!
      write_varuint(zigzag)
    end

    def write_bytes(bytes : Bytes) : Nil
      write_varuint(bytes.size.to_u64)
      @io.write(bytes) unless bytes.empty?
    end

    def write_string(value : String) : Nil
      write_bytes(value.to_slice)
    end

    def write_quantized(value : Float64, quant : Quantization) : Nil
      raw = quant.encode(value)
      if quant.bits <= 8
        write_u8(raw.to_u8)
      elsif quant.bits <= 16
        write_u16(raw.to_u16)
      else
        write_u32(raw.to_u32)
      end
    end

    # Packs a unit quaternion `(x, y, z, w)` into 4 bytes using smallest-three
    # encoding: 2 bits for the largest-magnitude component index + three 10-bit
    # signed components scaled over `[-1/sqrt(2), +1/sqrt(2)]`.
    def write_smallest_three_quat(x : Float32, y : Float32, z : Float32, w : Float32) : Nil
      len = ::Math.sqrt((x * x + y * y + z * z + w * w).to_f64)
      comps = if len > 1e-12
                inv = (1.0 / len).to_f32
                StaticArray[x * inv, y * inv, z * inv, w * inv]
              else
                StaticArray[0_f32, 0_f32, 0_f32, 1_f32]
              end
      largest = 0
      largest_abs = comps[0].abs
      (1..3).each do |idx|
        val = comps[idx].abs
        if val > largest_abs
          largest = idx
          largest_abs = val
        end
      end
      sign = comps[largest] < 0_f32 ? -1_f32 : 1_f32
      inv_range = 1.4142135623730951 # sqrt(2)
      packed = largest.to_u32 << 30
      shift = 20
      4.times do |idx|
        next if idx == largest
        v = (comps[idx] * sign).to_f64 * inv_range
        q = ((v * 0.5 + 0.5).clamp(0.0, 1.0) * 1023.0).round.to_u32.clamp(0_u32, 1023_u32)
        packed |= (q << shift)
        shift -= 10
      end
      write_u32(packed)
    end
  end

  # Zero-allocation bounds-checked binary reader over a `Bytes` slice.
  class BinaryReader
    getter bytes : Bytes
    getter offset : Int32

    def initialize(@bytes : Bytes, @offset : Int32 = 0)
    end

    def remaining : Int32
      @bytes.size - @offset
    end

    def eof? : Bool
      @offset >= @bytes.size
    end

    private def ensure_available(count : Int32) : Nil
      if count < 0 || @offset + count > @bytes.size
        raise Error.new("Unexpected end of binary buffer (need #{count} bytes, #{remaining} remaining)",
          code: "binary_eof")
      end
    end

    def read_bool : Bool
      read_u8 != 0_u8
    end

    def read_u8 : UInt8
      ensure_available(1)
      val = @bytes.unsafe_fetch(@offset)
      @offset += 1
      val
    end

    def read_i8 : Int8
      read_u8.to_i8!
    end

    def read_u16 : UInt16
      ensure_available(2)
      val = IO::ByteFormat::LittleEndian.decode(UInt16, @bytes[@offset, 2])
      @offset += 2
      val
    end

    def read_i16 : Int16
      ensure_available(2)
      val = IO::ByteFormat::LittleEndian.decode(Int16, @bytes[@offset, 2])
      @offset += 2
      val
    end

    def read_u32 : UInt32
      ensure_available(4)
      val = IO::ByteFormat::LittleEndian.decode(UInt32, @bytes[@offset, 4])
      @offset += 4
      val
    end

    def read_i32 : Int32
      ensure_available(4)
      val = IO::ByteFormat::LittleEndian.decode(Int32, @bytes[@offset, 4])
      @offset += 4
      val
    end

    def read_u64 : UInt64
      ensure_available(8)
      val = IO::ByteFormat::LittleEndian.decode(UInt64, @bytes[@offset, 8])
      @offset += 8
      val
    end

    def read_i64 : Int64
      ensure_available(8)
      val = IO::ByteFormat::LittleEndian.decode(Int64, @bytes[@offset, 8])
      @offset += 8
      val
    end

    def read_f32 : Float32
      ensure_available(4)
      val = IO::ByteFormat::LittleEndian.decode(Float32, @bytes[@offset, 4])
      @offset += 4
      val
    end

    def read_f64 : Float64
      ensure_available(8)
      val = IO::ByteFormat::LittleEndian.decode(Float64, @bytes[@offset, 8])
      @offset += 8
      val
    end

    def read_varuint : UInt64
      result = 0_u64
      shift = 0
      loop do
        raise Error.new("Varuint overflow", code: "binary_corrupt") if shift >= 64
        byte = read_u8
        result |= (byte & 0x7F_u8).to_u64 << shift
        break if (byte & 0x80_u8) == 0_u8
        shift += 7
      end
      result
    end

    def read_varint : Int64
      zigzag = read_varuint
      ((zigzag >> 1).to_i64!) ^ -(zigzag & 1_u64).to_i64!
    end

    def read_bytes : Bytes
      len = read_varuint
      raise Error.new("Binary slice length out of bounds: #{len}", code: "binary_corrupt") if len > remaining.to_u64
      count = len.to_i32
      slice = @bytes[@offset, count].dup
      @offset += count
      slice
    end

    def read_string : String
      len = read_varuint
      raise Error.new("Binary string length out of bounds: #{len}", code: "binary_corrupt") if len > remaining.to_u64
      count = len.to_i32
      str = String.new(@bytes[@offset, count])
      @offset += count
      str
    end

    def read_quantized(quant : Quantization) : Float64
      raw = if quant.bits <= 8
              read_u8.to_u64
            elsif quant.bits <= 16
              read_u16.to_u64
            else
              read_u32.to_u64
            end
      quant.decode(raw)
    end

    def read_smallest_three_quat : Tuple(Float32, Float32, Float32, Float32)
      packed = read_u32
      largest = (packed >> 30).to_i32
      scale = 0.7071067811865475 # 1 / sqrt(2)
      comps = StaticArray(Float32, 4).new(0_f32)
      sum_sq = 0.0
      shift = 20
      4.times do |idx|
        next if idx == largest
        q = (packed >> shift) & 0x3FF_u32
        shift -= 10
        v = ((q.to_f64 / 1023.0) * 2.0 - 1.0) * scale
        comps[idx] = v.to_f32
        sum_sq += v * v
      end
      comps[largest] = ::Math.sqrt({1.0 - sum_sq, 0.0}.max).to_f32
      {comps[0], comps[1], comps[2], comps[3]}
    end
  end
end
