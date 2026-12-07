module Garnet::Reflect
  # Annotates a reflected Crystal `struct` or `class` with its canonical schema
  # ID, version, role, and editor metadata.
  #
  # Arguments:
  # - `id : String` (defaults to underscored type name)
  # - `version : Int32` (default `1`)
  # - `role : Symbol` (`:component`, `:resource`, `:data`, `:state`, `:record`)
  # - `live : Bool` (default `true`)
  # - `label : String`, `category : String`, `description : String`
  annotation Type
  end

  # Annotates an instance variable as a reflected field shared across editor
  # inspection, JSON Schema, save/load, animations, expressions, and replication.
  #
  # Arguments:
  # - `key : String` (serialized key, defaults to ivar name)
  # - `min`, `max`, `step` (numeric range/step constraints)
  # - `non_empty : Bool`, `positive : Bool`, `normalized : Bool`, `pattern : String`
  # - `min_length : Int32`, `max_length : Int32`
  # - `default` (explicit default overriding ivar initializer)
  # - `label : String`, `doc : String`, `group : String`, `units : String`, `read_only : Bool`
  # - `visible_if` (either `{field_name, value}` tuple or expression `String`)
  # - `asset : String` (asset kind for `String` references)
  # - `slot` (event slot constant for `ActionLink` fields)
  # - `required_components : Array(String)` (for multi-component entity refs)
  # - `replicate : Bool` (include in network replication)
  # - `quantize` (`{min, max, bits}` tuple for replicated floats)
  # - `authority : Symbol` (`:server`, `:client`, `:shared`)
  # - `interpolate : Bool` (remote snapshot interpolation hint)
  # - `animate : Bool` (expose to animation tracks)
  # - `save : Bool` (include in world save persistence)
  # - `expose : Bool` (expose to expressions, default `true`)
  annotation Field
  end

  # Optional custom discriminator tag name for a variant inside a `TaggedUnion`.
  annotation Tag
  end

  # Include `Garnet::Reflect::Object` in any `struct` or `class` with
  # `@[Garnet::Reflect::Field]` instance variables to generate:
  # - `self.reflect_type_info : TypeInfo`
  # - `self.reflect_resolve_path(path : String) : FieldPath?`
  # - Zero-allocation scalar/lane accessors (`#reflect_read_scalar`,
  #   `#reflect_with_scalar`, `self.reflect_write_scalar_ptr`)
  # - Zero-allocation streaming binary + bitmask delta codecs
  #   (`#reflect_diff_mask`, `#reflect_write_binary`, `self.reflect_read_binary`)
  # - Direct streaming JSON codecs (`#reflect_write_json`, `self.reflect_read_json`)
  module Object
    macro included
      {% verbatim do %}
        @@__reflect_type_info : Garnet::Reflect::TypeInfo? = nil

        # Clears the memoized `TypeInfo` so dynamic hot-reloads regenerate
        # updated labels, bounds, defaults, and visibility rules.
        def self.reset_reflect_type_info! : Nil
          @@__reflect_type_info = nil
        end

        # Static compile-time reflection metadata, memoized per type.
        def self.reflect_type_info : Garnet::Reflect::TypeInfo
          @@__reflect_type_info ||= begin
            {% begin %}
              {% ann = @type.annotation(Garnet::Reflect::Type) %}
              {% id = (ann && ann[:id]) ? ann[:id] : @type.name.gsub(/::/, ".").underscore.stringify %}
              {% version = (ann && ann[:version]) ? ann[:version] : 1 %}
              {% role_sym = (ann && ann[:role]) ? ann[:role] : :record %}
              {% live = (ann && ann[:live] != nil) ? ann[:live] : true %}
              {% label = (ann && ann[:label]) ? ann[:label] : nil %}
              {% category = (ann && ann[:category]) ? ann[:category] : nil %}
              {% description = (ann && ann[:description]) ? ann[:description] : nil %}

              role = case {{ role_sym }}
                     when :component    then Garnet::Reflect::TypeRole::Component
                     when :resource     then Garnet::Reflect::TypeRole::Resource
                     when :data         then Garnet::Reflect::TypeRole::Data
                     when :state        then Garnet::Reflect::TypeRole::State
                     when :tagged_union then Garnet::Reflect::TypeRole::TaggedUnion
                     else                    Garnet::Reflect::TypeRole::Record
                     end

              fields = [] of Garnet::Reflect::FieldInfo
              {% idx = 0 %}
              {% for ivar in @type.instance_vars %}
                {% fann = ivar.annotation(Garnet::Reflect::Field) %}
                {% if fann %}
                  {% key = fann[:key] || ivar.name.stringify %}
                  constraints = [] of Garnet::Reflect::Constraint
                  {% if fann[:min] != nil || fann[:max] != nil %}
                    constraints << Garnet::Reflect::Constraint.range({{ fann[:min] }}, {{ fann[:max] }})
                  {% end %}
                  {% if fann[:min_length] != nil || fann[:max_length] != nil %}
                    constraints << Garnet::Reflect::Constraint.length({{ fann[:min_length] }}, {{ fann[:max_length] }})
                  {% end %}
                  {% if fann[:step] != nil %}
                    constraints << Garnet::Reflect::Constraint.step({{ fann[:step] }})
                  {% end %}
                  {% if fann[:non_empty] %}
                    constraints << Garnet::Reflect::Constraint.non_empty
                  {% end %}
                  {% if fann[:positive] %}
                    constraints << Garnet::Reflect::Constraint.positive
                  {% end %}
                  {% if fann[:normalized] %}
                    constraints << Garnet::Reflect::Constraint.normalized
                  {% end %}
                  {% if fann[:pattern] != nil %}
                    constraints << Garnet::Reflect::Constraint.pattern({{ fann[:pattern] }})
                  {% end %}

                  visibility = nil.as(Garnet::Reflect::VisibilityRule?)
                  {% if fann[:visible_if] != nil %}
                    {% vis = fann[:visible_if] %}
                    {% if vis.is_a?(StringLiteral) %}
                      visibility = Garnet::Reflect::VisibilityRule.expression({{ vis }})
                    {% elsif vis.is_a?(TupleLiteral) && vis.size == 2 %}
                      visibility = Garnet::Reflect::VisibilityRule.sibling({{ vis[0].stringify }}, Garnet::Reflect::Codec.to_json_any({{ vis[1] }}))
                    {% end %}
                  {% end %}

                  quant = nil.as(Garnet::Reflect::Quantization?)
                  {% if fann[:quantize] != nil %}
                    {% q = fann[:quantize] %}
                    {% if q.is_a?(TupleLiteral) && q.size == 3 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }}, {{ q[2] }})
                    {% elsif q.is_a?(TupleLiteral) && q.size == 2 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }})
                    {% end %}
                  {% end %}

                  default_any = nil.as(JSON::Any?)
                  {% if fann[:default] != nil %}
                    default_any = Garnet::Reflect::Codec.to_json_any({{ fann[:default] }})
                  {% elsif ivar.has_default_value? %}
                    default_val = {{ ivar.default_value }}
                    default_any = Garnet::Reflect::Codec.to_json_any(default_val) unless default_val.nil?
                  {% end %}

                  fields << Garnet::Reflect::Codec.field_info(
                    {{ idx }},
                    {{ ivar.name.stringify }},
                    {{ key }},
                    {{ ivar.type }},
                    default: default_any,
                    label: {{ fann[:label] }},
                    doc: {{ fann[:doc] }},
                    group: {{ fann[:group] }},
                    units: {{ fann[:units] }},
                    read_only: {{ fann[:read_only] || false }},
                    constraints: constraints,
                    visibility: visibility,
                    asset: {{ fann[:asset] }},
                    event_slot: {{ fann[:slot] ? "#{fann[:slot]}.id".id : nil }},
                    required_components: {{ fann[:required_components] }},
                    replicate: {{ fann[:replicate] || false }},
                    quantization: quant,
                    authority: {{ fann[:authority] }},
                    interpolate: {{ fann[:interpolate] || false }},
                    animate: {{ fann[:animate] || false }},
                    save: {{ fann[:save] || false }},
                    expose: {{ fann[:expose] == nil ? true : fann[:expose] }}
                  )
                  {% idx += 1 %}
                {% end %}
              {% end %}

              Garnet::Reflect::TypeInfo.new(
                {{ id }},
                {{ @type.name.stringify }},
                fields,
                version: {{ version }},
                role: role,
                label: {{ label }},
                category: {{ category }},
                description: {{ description }},
                live: {{ live }}
              )
            {% end %}
          end
        end

        # Resolves a field path (such as `"hp"` or `"position.x"`) into a
        # compile-time `(field_index, lane)` pair once at bind time.
        def self.reflect_resolve_path(path : String) : Garnet::Reflect::FieldPath?
          {% begin %}
            dot = path.index('.')
            head = dot ? path[0, dot] : path
            tail = dot ? path[(dot + 1)..] : nil
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                {% key = fann[:key] || ivar.name.stringify %}
                if head == {{ key }} || head == {{ ivar.name.stringify }}
                  if sub = tail
                    lane = Garnet::Reflect::Codec.lane_index({{ ivar.type }}, sub)
                    return lane ? Garnet::Reflect::FieldPath.new({{ idx }}, lane) : nil
                  end
                  return Garnet::Reflect::FieldPath.new({{ idx }}, -1)
                end
                {% idx += 1 %}
              {% end %}
            {% end %}
            nil
          {% end %}
        end

        # Zero-allocation direct scalar/lane read by resolved field index.
        def reflect_read_scalar(field_index : Int32, lane : Int32 = -1) : Garnet::Reflect::ScalarValue
          {% begin %}
            {% idx = 0 %}
            case field_index
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                when {{ idx }}
                  Garnet::Reflect::Codec.read_scalar(@{{ ivar.name }}, lane)
                {% idx += 1 %}
              {% end %}
            {% end %}
            else
              nil
            end
          {% end %}
        end

        # Returns a copy of `self` with numeric scalar/lane *field_index* set to
        # *value* (for immutable value `struct`s). For `class` types, mutates in
        # place and returns `self`.
        def reflect_with_scalar(field_index : Int32, value : Float64, lane : Int32 = -1) : self
          {% begin %}
            {% if @type.struct? %}
              {% idx = 0 %}
              case field_index
              {% for ivar in @type.instance_vars %}
                {% fann = ivar.annotation(Garnet::Reflect::Field) %}
                {% if fann %}
                  when {{ idx }}
                    updated = Garnet::Reflect::Codec.with_scalar(@{{ ivar.name }}, value, lane)
                    {% if @type.methods.any? { |method| method.name == "copy_with" } %}
                      return copy_with({{ ivar.name }}: updated)
                    {% else %}
                      return self.class.new(
                        {% for other in @type.instance_vars %}
                          {% if other.name == ivar.name %}
                            {{ other.name }}: updated,
                          {% else %}
                            {{ other.name }}: @{{ other.name }},
                          {% end %}
                        {% end %}
                      )
                    {% end %}
                  {% idx += 1 %}
                {% end %}
              {% end %}
              else
                self
              end
            {% else %}
              reflect_set_scalar(field_index, value, lane)
              self
            {% end %}
          {% end %}
        end

        # Mutates a mutable `class` instance's reflected field in place.
        def reflect_set_scalar(field_index : Int32, value : Float64, lane : Int32 = -1) : Bool
          {% begin %}
            {% if @type.struct? %}
              false
            {% else %}
              {% idx = 0 %}
              case field_index
              {% for ivar in @type.instance_vars %}
                {% fann = ivar.annotation(Garnet::Reflect::Field) %}
                {% if fann %}
                  when {{ idx }}
                    @{{ ivar.name }} = Garnet::Reflect::Codec.with_scalar(@{{ ivar.name }}, value, lane)
                    true
                  {% idx += 1 %}
                {% end %}
              {% end %}
              else
                false
              end
            {% end %}
          {% end %}
        end

        # Zero-allocation in-place pointer write used by ECS `ComponentStore` /
        # animation systems to mutate struct components directly in storage.
        def self.reflect_write_scalar_ptr(ptr : Pointer(self), field_index : Int32, value : Float64, lane : Int32 = -1) : Bool
          return false if field_index < 0
          {% if @type.struct? %}
            ptr.value = ptr.value.reflect_with_scalar(field_index, value, lane)
            true
          {% else %}
            ptr.value.reflect_set_scalar(field_index, value, lane)
          {% end %}
        end

        # Bitmask of reflected fields that differ between `self` and *other*.
        # When *replicated_only* is true, only fields marked `replicate: true`
        # are tested.
        def reflect_diff_mask(other : self, *, replicated_only : Bool = false) : UInt64
          {% begin %}
            mask = 0_u64
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                {% if idx < 64 %}
                  {% rep = fann[:replicate] || false %}
                  if (!replicated_only || {{ rep }}) && @{{ ivar.name }} != other.@{{ ivar.name }}
                    mask |= (1_u64 << {{ idx }})
                  end
                {% end %}
                {% idx += 1 %}
              {% end %}
            {% end %}
            mask
          {% end %}
        end

        # Writes a field-presence bitmask followed by each selected reflected
        # field in compact little-endian binary format.
        def reflect_write_binary(
          writer : Garnet::Reflect::BinaryWriter,
          mask : UInt64 = UInt64::MAX,
          *,
          replicated_only : Bool = false,
          saved_only : Bool = false,
        ) : Nil
          {% begin %}
            effective = 0_u64
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                {% if idx < 64 %}
                  {% rep = fann[:replicate] || false %}
                  {% sav = fann[:save] || false %}
                  effective |= (1_u64 << {{ idx }}) if (!replicated_only || {{ rep }}) && (!saved_only || {{ sav }}) && (mask & (1_u64 << {{ idx }})) != 0_u64
                {% end %}
                {% idx += 1 %}
              {% end %}
            {% end %}
            writer.write_varuint(effective)
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                {% if idx < 64 %}
                  if (effective & (1_u64 << {{ idx }})) != 0_u64
                    quant = nil.as(Garnet::Reflect::Quantization?)
                    {% if fann[:quantize] != nil %}
                      {% q = fann[:quantize] %}
                      {% if q.is_a?(TupleLiteral) && q.size == 3 %}
                        quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }}, {{ q[2] }})
                      {% elsif q.is_a?(TupleLiteral) && q.size == 2 %}
                        quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }})
                      {% end %}
                    {% end %}
                    {% if ivar.type.union? && ivar.type.union_types.includes?(Nil) %}
                      Garnet::Reflect::Codec.write_binary_nullable(writer, @{{ ivar.name }}, quant)
                    {% else %}
                      Garnet::Reflect::Codec.write_binary(writer, @{{ ivar.name }}, quant)
                    {% end %}
                  end
                {% end %}
                {% idx += 1 %}
              {% end %}
            {% end %}
          {% end %}
        end

        # Reads a bitmask-encoded binary record, merging partial deltas onto
        # *base* (or field defaults when *base* is `nil`).
        def self.reflect_read_binary(reader : Garnet::Reflect::BinaryReader, base : self? = nil) : self
          {% begin %}
            mask = reader.read_varuint
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                %val{idx} = if (mask & (1_u64 << {{ idx }})) != 0_u64
                  quant = nil.as(Garnet::Reflect::Quantization?)
                  {% if fann[:quantize] != nil %}
                    {% q = fann[:quantize] %}
                    {% if q.is_a?(TupleLiteral) && q.size == 3 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }}, {{ q[2] }})
                    {% elsif q.is_a?(TupleLiteral) && q.size == 2 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }})
                    {% end %}
                  {% end %}
                  Garnet::Reflect::Codec.read_binary(reader, {{ ivar.type }}, quant)
                elsif b = base
                  b.@{{ ivar.name }}
                else
                  {% if ivar.has_default_value? %}
                    {{ ivar.default_value }}
                  {% elsif ivar.type.union? && ivar.type.union_types.includes?(Nil) %}
                    nil.as({{ ivar.type }})
                  {% else %}
                    raise Garnet::Reflect::Error.new("Missing required binary field #{{{ ivar.name.stringify }}} for #{{{ @type.name.stringify }}}", code: "missing_field", path: {{ ivar.name.stringify }})
                  {% end %}
                end
                {% idx += 1 %}
              {% end %}
            {% end %}

            if b = base
              {% if @type.methods.any? { |method| method.name == "copy_with" } %}
                b.copy_with(
                  {% idx = 0 %}
                  {% for ivar in @type.instance_vars %}
                    {% if ivar.annotation(Garnet::Reflect::Field) %}
                      {{ ivar.name }}: %val{idx},
                      {% idx += 1 %}
                    {% end %}
                  {% end %}
                )
              {% else %}
                new(
                  {% idx = 0 %}
                  {% for ivar in @type.instance_vars %}
                    {% if ivar.annotation(Garnet::Reflect::Field) %}
                      {{ ivar.name }}: %val{idx},
                      {% idx += 1 %}
                    {% end %}
                  {% end %}
                )
              {% end %}
            else
              new(
                {% idx = 0 %}
                {% for ivar in @type.instance_vars %}
                  {% if ivar.annotation(Garnet::Reflect::Field) %}
                    {{ ivar.name }}: %val{idx},
                    {% idx += 1 %}
                  {% end %}
                {% end %}
              )
            end
          {% end %}
        end

        # Streams this object's fields into an already-open JSON object in *builder*.
        def reflect_write_fields_json(builder : JSON::Builder, *, include_nil : Bool = false, saved_only : Bool = false) : Nil
          {% begin %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                {% key = fann[:key] || ivar.name.stringify %}
                {% save_flag = fann[:save] || false %}
                if !saved_only || {{ save_flag }}
                  val = @{{ ivar.name }}
                  if !val.nil? || include_nil
                    builder.field({{ key }}) { Garnet::Reflect::Codec.write_json(builder, val) }
                  end
                end
              {% end %}
            {% end %}
          {% end %}
        end

        # Streams this object directly into *builder* without intermediate
        # `Hash(String, JSON::Any)` allocations.
        def reflect_write_json(builder : JSON::Builder, *, include_nil : Bool = false, saved_only : Bool = false) : Nil
          builder.object do
            reflect_write_fields_json(builder, include_nil: include_nil, saved_only: saved_only)
          end
        end

        # Streams directly from *parser* without intermediate `JSON::Any` DOM
        # allocations, optionally merging onto *base*.
        def self.reflect_read_json(parser : JSON::PullParser, base : self? = nil) : self
          {% begin %}
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% if ivar.annotation(Garnet::Reflect::Field) %}
                %set{idx} = false
                %val{idx} = uninitialized {{ ivar.type }}
                {% idx += 1 %}
              {% end %}
            {% end %}

            parser.read_object do |key|
              {% idx = 0 %}
              case key
              {% for ivar in @type.instance_vars %}
                {% fann = ivar.annotation(Garnet::Reflect::Field) %}
                {% if fann %}
                  {% field_key = fann[:key] || ivar.name.stringify %}
                  when {{ field_key }}
                    %val{idx} = Garnet::Reflect::Codec.read_json(parser, {{ ivar.type }})
                    %set{idx} = true
                  {% idx += 1 %}
                {% end %}
              {% end %}
              else
                parser.skip
              end
            end

            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                unless %set{idx}
                  %val{idx} = if b = base
                    b.@{{ ivar.name }}
                  else
                    {% if ivar.has_default_value? %}
                      {{ ivar.default_value }}
                    {% elsif ivar.type.union? && ivar.type.union_types.includes?(Nil) %}
                      nil.as({{ ivar.type }})
                    {% else %}
                      raise Garnet::Reflect::Error.new("Missing required JSON field #{{{ (fann[:key] || ivar.name.stringify) }}} for #{{{ @type.name.stringify }}}", code: "missing_field", path: {{ fann[:key] || ivar.name.stringify }})
                    {% end %}
                  end
                end
                {% idx += 1 %}
              {% end %}
            {% end %}

            if b = base
              {% if @type.methods.any? { |method| method.name == "copy_with" } %}
                b.copy_with(
                  {% idx = 0 %}
                  {% for ivar in @type.instance_vars %}
                    {% if ivar.annotation(Garnet::Reflect::Field) %}
                      {{ ivar.name }}: %val{idx},
                      {% idx += 1 %}
                    {% end %}
                  {% end %}
                )
              {% else %}
                new(
                  {% idx = 0 %}
                  {% for ivar in @type.instance_vars %}
                    {% if ivar.annotation(Garnet::Reflect::Field) %}
                      {{ ivar.name }}: %val{idx},
                      {% idx += 1 %}
                    {% end %}
                  {% end %}
                )
              {% end %}
            else
              new(
                {% idx = 0 %}
                {% for ivar in @type.instance_vars %}
                  {% if ivar.annotation(Garnet::Reflect::Field) %}
                    {{ ivar.name }}: %val{idx},
                    {% idx += 1 %}
                  {% end %}
                {% end %}
              )
            end
          {% end %}
        end

        # Applies a JSON object patch directly onto a mutable `class` instance,
        # preserving non-reflected runtime state and unspecified fields.
        def reflect_merge_json(parser : JSON::PullParser) : Nil
          {% begin %}
            {% if @type.struct? %}
              parser.skip
            {% else %}
              parser.read_object do |key|
                case key
                {% for ivar in @type.instance_vars %}
                  {% fann = ivar.annotation(Garnet::Reflect::Field) %}
                  {% if fann %}
                    {% field_key = fann[:key] || ivar.name.stringify %}
                    when {{ field_key }}
                      @{{ ivar.name }} = Garnet::Reflect::Codec.read_json(parser, {{ ivar.type }})
                  {% end %}
                {% end %}
                else
                  parser.skip
                end
              end
            {% end %}
          {% end %}
        end

        # Applies a bitmask-encoded binary delta directly onto a mutable `class`
        # instance, preserving non-reflected runtime state and unset fields.
        def reflect_merge_binary(reader : Garnet::Reflect::BinaryReader) : Nil
          {% begin %}
            mask = reader.read_varuint
            {% idx = 0 %}
            {% for ivar in @type.instance_vars %}
              {% fann = ivar.annotation(Garnet::Reflect::Field) %}
              {% if fann %}
                if (mask & (1_u64 << {{ idx }})) != 0_u64
                  quant = nil.as(Garnet::Reflect::Quantization?)
                  {% if fann[:quantize] != nil %}
                    {% q = fann[:quantize] %}
                    {% if q.is_a?(TupleLiteral) && q.size == 3 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }}, {{ q[2] }})
                    {% elsif q.is_a?(TupleLiteral) && q.size == 2 %}
                      quant = Garnet::Reflect::Quantization.new({{ q[0] }}, {{ q[1] }})
                    {% end %}
                  {% end %}
                  value = Garnet::Reflect::Codec.read_binary(reader, {{ ivar.type }}, quant)
                  {% unless @type.struct? %}
                    @{{ ivar.name }} = value
                  {% end %}
                end
                {% idx += 1 %}
              {% end %}
            {% end %}
          {% end %}
        end

        def reflect_to_json(*, include_nil : Bool = false, saved_only : Bool = false) : String
          JSON.build { |json| reflect_write_json(json, include_nil: include_nil, saved_only: saved_only) }
        end

        def self.reflect_from_json(source : String | IO, base : self? = nil) : self
          reflect_read_json(JSON::PullParser.new(source), base)
        end

        def reflect_to_json_hash(*, include_nil : Bool = false, saved_only : Bool = false) : Hash(String, JSON::Any)
          JSON.parse(reflect_to_json(include_nil: include_nil, saved_only: saved_only)).as_h
        end

        def self.reflect_from_json_hash(values : Hash(String, JSON::Any), base : self? = nil) : self
          reflect_from_json(values.to_json, base)
        end
      {% end %}
    end
  end
end
