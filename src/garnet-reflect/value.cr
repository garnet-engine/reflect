module Garnet::Reflect
  # Stack-allocated scalar value used by zero-allocation animation tracks and
  # expression evaluators when reading reflected fields directly.
  alias ScalarValue = Bool | Int64 | Float64 | String | Nil

  # Open, compile-time extensible codec registry.
  #
  # Any shard (such as `garnet-math`, `garnet-color`, `garnet-animation`,
  # `garnet-gameplay`, `garnet-ecs`, `garnet-graphics`, or `garnet-scene-data`)
  # can reopen `Garnet::Reflect::Codec` and add overloads for its own value
  # types without introducing circular shard dependencies.
  module Codec
    # ---- FieldKind & FieldInfo ----

    def self.kind(type : Bool.class) : FieldKind
      FieldKind::Boolean
    end

    def self.kind(type : Int8.class | Int16.class | Int32.class | Int64.class | UInt8.class | UInt16.class | UInt32.class | UInt64.class) : FieldKind
      FieldKind::Integer
    end

    def self.kind(type : Float32.class | Float64.class) : FieldKind
      FieldKind::Float
    end

    def self.kind(type : String.class) : FieldKind
      FieldKind::Text
    end

    def self.kind(type : Time::Span.class) : FieldKind
      FieldKind::TimeSpan
    end

    def self.kind(type : Bytes.class) : FieldKind
      FieldKind::Custom
    end

    def self.kind(type : T.class) : FieldKind forall T
      {% if T < ::Enum %}
        {% if T.annotation(::Flags) %}
          FieldKind::BitFlags
        {% else %}
          FieldKind::Enum
        {% end %}
      {% elsif T < ::Array %}
        FieldKind::Array
      {% elsif T < ::Set %}
        FieldKind::Set
      {% elsif T < ::Hash %}
        FieldKind::Map
      {% elsif T < Garnet::Reflect::TaggedUnion %}
        FieldKind::TaggedUnion
      {% elsif T < Garnet::Reflect::Object %}
        FieldKind::Record
      {% elsif T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          kind({{ non_nil.first }})
        {% else %}
          {% raise "Garnet::Reflect does not support untagged union #{T}; wrap it with Garnet::Reflect.tagged_union" %}
        {% end %}
      {% else %}
        FieldKind::Custom
      {% end %}
    end

    # Maps a sub-field name (e.g. `"x"`, `"r"`) to a 0-based numeric lane index,
    # or `nil` for scalar/opaque types.
    def self.lane_index(type : T.class, name : String) : Int32? forall T
      {% if T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          lane_index({{ non_nil.first }}, name)
        {% else %}
          nil
        {% end %}
      {% else %}
        nil
      {% end %}
    end

    # Builds `FieldInfo` metadata for *type* (recursing into `Array`, `Set`,
    # `Map`, `Record`, `Enum`, `BitFlags`, and `TaggedUnion`).
    def self.field_info(
      index : Int32,
      name : String,
      key : String,
      type : T.class,
      *,
      required : Bool? = nil,
      default : JSON::Any? = nil,
      label : String? = nil,
      doc : String? = nil,
      group : String? = nil,
      units : String? = nil,
      read_only : Bool = false,
      constraints : Array(Constraint) = [] of Constraint,
      visibility : VisibilityRule? = nil,
      asset : String? = nil,
      event_slot : String? = nil,
      required_components : Array(String)? = nil,
      replicate : Bool = false,
      quantization : Quantization? = nil,
      authority : Symbol? = nil,
      interpolate : Bool = false,
      animate : Bool = false,
      save : Bool = false,
      expose : Bool = true,
    ) : FieldInfo forall T
      {% if T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          field_info(
            index, name, key, {{ non_nil.first }},
            required: required.nil? ? false : required,
            default: default, label: label, doc: doc, group: group, units: units,
            read_only: read_only, constraints: constraints, visibility: visibility,
            asset: asset, event_slot: event_slot, required_components: required_components,
            replicate: replicate, quantization: quantization, authority: authority,
            interpolate: interpolate, animate: animate, save: save, expose: expose
          )
        {% else %}
          {% raise "Garnet::Reflect does not support untagged union #{T}; wrap it with Garnet::Reflect.tagged_union" %}
        {% end %}
      {% else %}
        resolved_kind = asset ? FieldKind::Asset : kind(T)
        options = nil.as(Array(String)?)
        element = nil.as(FieldInfo?)
        children = nil.as(Array(FieldInfo)?)
        variants = nil.as(Array(VariantInfo)?)
        tag_field = nil.as(String?)
        ref_type = asset
        custom_type = nil.as(String?)

        {% if T < ::Enum %}
          options = T.names.map(&.underscore)
          {% if T.annotation(::Flags) %}
            options.reject! { |entry| entry == "none" || entry == "all" }
          {% end %}
        {% elsif T < ::Array %}
          element = field_info(0, "item", "item", {{ T.type_vars.first }}, required: true)
        {% elsif T < ::Set %}
          element = field_info(0, "item", "item", {{ T.type_vars.first }}, required: true)
        {% elsif T < ::Hash %}
          {% unless T.type_vars.first == String %}
            {% raise "Garnet::Reflect::FieldKind::Map requires String keys (got #{T})" %}
          {% end %}
          element = field_info(0, "value", "value", {{ T.type_vars[1] }}, required: true)
        {% elsif T < Garnet::Reflect::TaggedUnion %}
          variants = T.reflect_variants
          tag_field = T.reflect_tag_field
        {% elsif T < Garnet::Reflect::Object %}
          children = T.reflect_type_info.fields
        {% end %}
        custom_type = T.name if resolved_kind.custom?

        FieldInfo.new(
          index: index,
          name: name,
          key: key,
          kind: resolved_kind,
          type_name: T.name,
          required: required.nil? ? true : required,
          default: default,
          label: label,
          doc: doc,
          group: group,
          units: units,
          read_only: read_only,
          constraints: constraints,
          visibility: visibility,
          options: options,
          element: element,
          children: children,
          variants: variants,
          tag_field: tag_field,
          reference_type: ref_type,
          required_components: required_components,
          event_slot: event_slot,
          custom_type: custom_type,
          replicate: replicate,
          quantization: quantization,
          authority: authority,
          interpolate: interpolate,
          animate: animate,
          save: save,
          expose: expose
        )
      {% end %}
    end

    # ---- Zero-Allocation Scalar / Lane Read & Write ----

    def self.read_scalar(value : Bool, lane : Int32 = -1) : ScalarValue
      value
    end

    def self.read_scalar(value : Int8 | Int16 | Int32 | Int64 | UInt8 | UInt16 | UInt32 | UInt64, lane : Int32 = -1) : ScalarValue
      value.to_i64
    end

    def self.read_scalar(value : Float32 | Float64, lane : Int32 = -1) : ScalarValue
      value.to_f64
    end

    def self.read_scalar(value : String, lane : Int32 = -1) : ScalarValue
      value
    end

    def self.read_scalar(value : Time::Span, lane : Int32 = -1) : ScalarValue
      value.total_seconds
    end

    def self.read_scalar(value : ::Enum, lane : Int32 = -1) : ScalarValue
      value.to_s.underscore
    end

    def self.read_scalar(value, lane : Int32 = -1) : ScalarValue
      nil
    end

    def self.with_scalar(current : Bool, scalar : Float64, lane : Int32 = -1) : Bool
      scalar != 0.0
    end

    def self.with_scalar(current : Int8, scalar : Float64, lane : Int32 = -1) : Int8
      scalar.round.to_i8
    end

    def self.with_scalar(current : Int16, scalar : Float64, lane : Int32 = -1) : Int16
      scalar.round.to_i16
    end

    def self.with_scalar(current : Int32, scalar : Float64, lane : Int32 = -1) : Int32
      scalar.round.to_i32
    end

    def self.with_scalar(current : Int64, scalar : Float64, lane : Int32 = -1) : Int64
      scalar.round.to_i64
    end

    def self.with_scalar(current : UInt8, scalar : Float64, lane : Int32 = -1) : UInt8
      scalar.round.to_u8
    end

    def self.with_scalar(current : UInt16, scalar : Float64, lane : Int32 = -1) : UInt16
      scalar.round.to_u16
    end

    def self.with_scalar(current : UInt32, scalar : Float64, lane : Int32 = -1) : UInt32
      scalar.round.to_u32
    end

    def self.with_scalar(current : UInt64, scalar : Float64, lane : Int32 = -1) : UInt64
      scalar.round.to_u64
    end

    def self.with_scalar(current : Float32, scalar : Float64, lane : Int32 = -1) : Float32
      scalar.to_f32
    end

    def self.with_scalar(current : Float64, scalar : Float64, lane : Int32 = -1) : Float64
      scalar
    end

    def self.with_scalar(current : Time::Span, scalar : Float64, lane : Int32 = -1) : Time::Span
      Time::Span.new(nanoseconds: (scalar * 1_000_000_000.0).round.to_i64)
    end

    def self.with_scalar(current : T, scalar : Float64, lane : Int32 = -1) : T forall T
      current
    end

    # ---- Streaming Binary Codec ----

    def self.write_binary(writer : BinaryWriter, value : Bool, quant : Quantization? = nil) : Nil
      writer.write_bool(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Int8, quant : Quantization? = nil) : Nil
      writer.write_i8(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Int16, quant : Quantization? = nil) : Nil
      writer.write_i16(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Int32, quant : Quantization? = nil) : Nil
      writer.write_varint(value.to_i64)
    end

    def self.write_binary(writer : BinaryWriter, value : Int64, quant : Quantization? = nil) : Nil
      writer.write_varint(value)
    end

    def self.write_binary(writer : BinaryWriter, value : UInt8, quant : Quantization? = nil) : Nil
      writer.write_u8(value)
    end

    def self.write_binary(writer : BinaryWriter, value : UInt16, quant : Quantization? = nil) : Nil
      writer.write_u16(value)
    end

    def self.write_binary(writer : BinaryWriter, value : UInt32, quant : Quantization? = nil) : Nil
      writer.write_varuint(value.to_u64)
    end

    def self.write_binary(writer : BinaryWriter, value : UInt64, quant : Quantization? = nil) : Nil
      writer.write_varuint(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Float32, quant : Quantization? = nil) : Nil
      if q = quant
        writer.write_quantized(value.to_f64, q)
      else
        writer.write_f32(value)
      end
    end

    def self.write_binary(writer : BinaryWriter, value : Float64, quant : Quantization? = nil) : Nil
      if q = quant
        writer.write_quantized(value, q)
      else
        writer.write_f64(value)
      end
    end

    def self.write_binary(writer : BinaryWriter, value : String, quant : Quantization? = nil) : Nil
      writer.write_string(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Bytes, quant : Quantization? = nil) : Nil
      writer.write_bytes(value)
    end

    def self.write_binary(writer : BinaryWriter, value : Time::Span, quant : Quantization? = nil) : Nil
      writer.write_i64(value.total_nanoseconds.to_i64)
    end

    def self.write_binary(writer : BinaryWriter, value : ::Enum, quant : Quantization? = nil) : Nil
      writer.write_varint(value.value.to_i64)
    end

    def self.write_binary(writer : BinaryWriter, value : ::Array(E), quant : Quantization? = nil) : Nil forall E
      writer.write_varuint(value.size.to_u64)
      value.each do |item|
        {% if E.nilable? %}
          write_binary_nullable(writer, item)
        {% else %}
          write_binary(writer, item)
        {% end %}
      end
    end

    def self.write_binary(writer : BinaryWriter, value : ::Set(E), quant : Quantization? = nil) : Nil forall E
      writer.write_varuint(value.size.to_u64)
      value.each do |item|
        {% if E.nilable? %}
          write_binary_nullable(writer, item)
        {% else %}
          write_binary(writer, item)
        {% end %}
      end
    end

    def self.write_binary(writer : BinaryWriter, value : ::Hash(String, V), quant : Quantization? = nil) : Nil forall V
      writer.write_varuint(value.size.to_u64)
      value.each do |k, v|
        writer.write_string(k)
        {% if V.nilable? %}
          write_binary_nullable(writer, v)
        {% else %}
          write_binary(writer, v)
        {% end %}
      end
    end

    def self.write_binary(writer : BinaryWriter, value : Garnet::Reflect::TaggedUnion, quant : Quantization? = nil) : Nil
      value.reflect_write_binary(writer)
    end

    def self.write_binary(writer : BinaryWriter, value : Garnet::Reflect::Object, quant : Quantization? = nil) : Nil
      value.reflect_write_binary(writer)
    end

    def self.write_binary_nullable(writer : BinaryWriter, value : T?, quant : Quantization? = nil) : Nil forall T
      if value.nil?
        writer.write_bool(false)
      else
        writer.write_bool(true)
        write_binary(writer, value, quant)
      end
    end

    def self.read_binary(reader : BinaryReader, type : Bool.class, quant : Quantization? = nil) : Bool
      reader.read_bool
    end

    def self.read_binary(reader : BinaryReader, type : Int8.class, quant : Quantization? = nil) : Int8
      reader.read_i8
    end

    def self.read_binary(reader : BinaryReader, type : Int16.class, quant : Quantization? = nil) : Int16
      reader.read_i16
    end

    def self.read_binary(reader : BinaryReader, type : Int32.class, quant : Quantization? = nil) : Int32
      reader.read_varint.to_i32
    end

    def self.read_binary(reader : BinaryReader, type : Int64.class, quant : Quantization? = nil) : Int64
      reader.read_varint
    end

    def self.read_binary(reader : BinaryReader, type : UInt8.class, quant : Quantization? = nil) : UInt8
      reader.read_u8
    end

    def self.read_binary(reader : BinaryReader, type : UInt16.class, quant : Quantization? = nil) : UInt16
      reader.read_u16
    end

    def self.read_binary(reader : BinaryReader, type : UInt32.class, quant : Quantization? = nil) : UInt32
      reader.read_varuint.to_u32
    end

    def self.read_binary(reader : BinaryReader, type : UInt64.class, quant : Quantization? = nil) : UInt64
      reader.read_varuint
    end

    def self.read_binary(reader : BinaryReader, type : Float32.class, quant : Quantization? = nil) : Float32
      if q = quant
        reader.read_quantized(q).to_f32
      else
        reader.read_f32
      end
    end

    def self.read_binary(reader : BinaryReader, type : Float64.class, quant : Quantization? = nil) : Float64
      if q = quant
        reader.read_quantized(q)
      else
        reader.read_f64
      end
    end

    def self.read_binary(reader : BinaryReader, type : String.class, quant : Quantization? = nil) : String
      reader.read_string
    end

    def self.read_binary(reader : BinaryReader, type : Bytes.class, quant : Quantization? = nil) : Bytes
      reader.read_bytes
    end

    def self.read_binary(reader : BinaryReader, type : Time::Span.class, quant : Quantization? = nil) : Time::Span
      Time::Span.new(nanoseconds: reader.read_i64)
    end

    def self.read_binary(reader : BinaryReader, type : T.class, quant : Quantization? = nil) : T forall T
      {% if T < ::Enum %}
        raw = reader.read_varint
        {% if T.annotation(::Flags) %}
          T.new(typeof(T::None.value).new(raw))
        {% else %}
          T.from_value?(raw) || raise Error.new("Unknown enum value #{raw} for #{T}", code: "invalid_enum")
        {% end %}
      {% elsif T < ::Array %}
        count = reader.read_varuint.to_i32
        Array({{ T.type_vars.first }}).new(count) { read_binary(reader, {{ T.type_vars.first }}) }
      {% elsif T < ::Set %}
        count = reader.read_varuint.to_i32
        result = Set({{ T.type_vars.first }}).new(count)
        count.times { result << read_binary(reader, {{ T.type_vars.first }}) }
        result
      {% elsif T < ::Hash %}
        count = reader.read_varuint.to_i32
        result = Hash(String, {{ T.type_vars[1] }}).new(initial_capacity: count)
        count.times do
          key = reader.read_string
          result[key] = read_binary(reader, {{ T.type_vars[1] }})
        end
        result
      {% elsif T < Garnet::Reflect::TaggedUnion %}
        T.reflect_read_binary(reader)
      {% elsif T < Garnet::Reflect::Object %}
        T.reflect_read_binary(reader)
      {% elsif T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          reader.read_bool ? read_binary(reader, {{ non_nil.first }}, quant) : nil
        {% else %}
          {% raise "Garnet::Reflect cannot decode untagged union #{T}" %}
        {% end %}
      {% else %}
        {% raise "No Garnet::Reflect::Codec binary decoder for #{T}" %}
      {% end %}
    end

    # ---- Streaming JSON Codec (Zero-intermediate-Hash/JSON::Any) ----

    def self.write_json(builder : JSON::Builder, value : Nil) : Nil
      builder.null
    end

    def self.write_json(builder : JSON::Builder, value : Bool) : Nil
      builder.bool(value)
    end

    def self.write_json(builder : JSON::Builder, value : Int8 | Int16 | Int32 | Int64 | UInt8 | UInt16 | UInt32 | UInt64) : Nil
      builder.number(value)
    end

    def self.write_json(builder : JSON::Builder, value : Float32) : Nil
      raise Error.new("Non-finite float cannot be serialized to JSON", code: "invalid_value") unless value.finite?
      builder.number(value)
    end

    def self.write_json(builder : JSON::Builder, value : Float64) : Nil
      raise Error.new("Non-finite float cannot be serialized to JSON", code: "invalid_value") unless value.finite?
      builder.number(value)
    end

    def self.write_json(builder : JSON::Builder, value : String) : Nil
      builder.string(value)
    end

    def self.write_json(builder : JSON::Builder, value : Bytes) : Nil
      builder.array do
        value.each { |byte| builder.number(byte) }
      end
    end

    def self.write_json(builder : JSON::Builder, value : Time::Span) : Nil
      builder.number(value.total_seconds)
    end

    def self.write_json(builder : JSON::Builder, value : T) : Nil forall T
      {% if T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          if value.nil?
            builder.null
          else
            write_json(builder, value)
          end
        {% else %}
          {% raise "No Garnet::Reflect::Codec JSON encoder for union #{T}" %}
        {% end %}
      {% elsif T < ::Enum %}
        {% if T.annotation(::Flags) %}
          builder.array do
            T.each do |member, _|
              next if member.value == 0
              # Only emit single-bit flags so combined aliases like `All` aren't duplicated.
              next unless (member.value & (member.value - 1)) == 0
              builder.string(member.to_s.underscore) if value.includes?(member)
            end
          end
        {% else %}
          builder.string(value.to_s.underscore)
        {% end %}
      {% elsif T < ::Array || T < ::Set %}
        builder.array do
          value.each { |item| write_json(builder, item) }
        end
      {% elsif T < ::Hash %}
        builder.object do
          value.each do |k, v|
            builder.field(k) { write_json(builder, v) }
          end
        end
      {% elsif T < Garnet::Reflect::TaggedUnion %}
        value.reflect_write_json(builder)
      {% elsif T < Garnet::Reflect::Object %}
        value.reflect_write_json(builder)
      {% else %}
        {% raise "No Garnet::Reflect::Codec JSON encoder for #{T}" %}
      {% end %}
    end

    def self.read_json(parser : JSON::PullParser, type : Bool.class) : Bool
      parser.read_bool
    end

    def self.read_json(parser : JSON::PullParser, type : Int8.class) : Int8
      parser.read_int.to_i8
    end

    def self.read_json(parser : JSON::PullParser, type : Int16.class) : Int16
      parser.read_int.to_i16
    end

    def self.read_json(parser : JSON::PullParser, type : Int32.class) : Int32
      parser.read_int.to_i32
    end

    def self.read_json(parser : JSON::PullParser, type : Int64.class) : Int64
      parser.read_int
    end

    def self.read_json(parser : JSON::PullParser, type : UInt8.class) : UInt8
      parser.read_int.to_u8
    end

    def self.read_json(parser : JSON::PullParser, type : UInt16.class) : UInt16
      parser.read_int.to_u16
    end

    def self.read_json(parser : JSON::PullParser, type : UInt32.class) : UInt32
      parser.read_int.to_u32
    end

    def self.read_json(parser : JSON::PullParser, type : UInt64.class) : UInt64
      parser.read_int.to_u64
    end

    def self.read_json(parser : JSON::PullParser, type : Float32.class) : Float32
      val = parser.read_float.to_f32
      raise Error.new("Float must be finite", code: "invalid_value") unless val.finite?
      val
    end

    def self.read_json(parser : JSON::PullParser, type : Float64.class) : Float64
      val = parser.read_float
      raise Error.new("Float must be finite", code: "invalid_value") unless val.finite?
      val
    end

    def self.read_json(parser : JSON::PullParser, type : String.class) : String
      parser.read_string
    end

    def self.read_json(parser : JSON::PullParser, type : Bytes.class) : Bytes
      bytes = IO::Memory.new
      parser.read_array { bytes.write_byte(parser.read_int.to_u8) }
      bytes.to_slice.dup
    end

    def self.read_json(parser : JSON::PullParser, type : Time::Span.class) : Time::Span
      seconds = parser.read_float
      Time::Span.new(nanoseconds: (seconds * 1_000_000_000.0).round.to_i64)
    end

    def self.read_json(parser : JSON::PullParser, type : T.class) : T forall T
      {% if T < ::Enum %}
        {% if T.annotation(::Flags) %}
          acc = T::None
          if parser.kind.begin_array?
            parser.read_array do
              name = parser.read_string
              parsed = T.parse?(name) || raise Error.new("Unknown flag #{name.inspect} for #{T}", code: "invalid_enum")
              acc |= parsed
            end
          elsif parser.kind.int?
            acc = T.new(typeof(T::None.value).new(parser.read_int))
          else
            name = parser.read_string
            acc = name.empty? ? T::None : (T.parse?(name) || raise Error.new("Unknown flag #{name.inspect} for #{T}", code: "invalid_enum"))
          end
          acc
        {% else %}
          name = parser.read_string
          T.parse?(name) || raise Error.new("Unknown enum value #{name.inspect} for #{T}", code: "invalid_enum")
        {% end %}
      {% elsif T < ::Array %}
        items = [] of {{ T.type_vars.first }}
        parser.read_array { items << read_json(parser, {{ T.type_vars.first }}) }
        items
      {% elsif T < ::Set %}
        items = Set({{ T.type_vars.first }}).new
        parser.read_array { items << read_json(parser, {{ T.type_vars.first }}) }
        items
      {% elsif T < ::Hash %}
        items = {} of String => {{ T.type_vars[1] }}
        parser.read_object do |key|
          items[key] = read_json(parser, {{ T.type_vars[1] }})
        end
        items
      {% elsif T < Garnet::Reflect::TaggedUnion %}
        T.reflect_read_json(parser)
      {% elsif T < Garnet::Reflect::Object %}
        T.reflect_read_json(parser)
      {% elsif T.union? %}
        {% non_nil = T.union_types.reject { |member| member == Nil } %}
        {% if non_nil.size == 1 %}
          if parser.kind.null?
            parser.read_null
            nil
          else
            read_json(parser, {{ non_nil.first }})
          end
        {% else %}
          {% raise "Garnet::Reflect cannot decode untagged union #{T}" %}
        {% end %}
      {% else %}
        {% raise "No Garnet::Reflect::Codec JSON decoder for #{T}" %}
      {% end %}
    end

    # Convenience conversion to `JSON::Any` (used for defaults and editor bridges).
    def self.to_json_any(value) : JSON::Any
      JSON.parse(JSON.build { |json| write_json(json, value) })
    end

    def self.from_json_any(value : JSON::Any, type : T.class) : T forall T
      read_json(JSON::PullParser.new(value.to_json), T)
    end
  end
end
