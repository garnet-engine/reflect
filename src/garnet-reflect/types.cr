module Garnet::Reflect
  # Error raised when reflection metadata, path resolution, validation, or
  # binary/JSON decoding fails.
  class Error < Exception
    getter code : String
    getter path : String

    def initialize(message : String, *, @code : String = "reflect_error", @path : String = "")
      super(message)
    end
  end

  # Semantic kind of a reflected field, shared across editors, JSON Schema,
  # animation tracks, expressions, save files, and binary replication.
  enum FieldKind
    Boolean
    Integer
    Float
    Text
    Enum
    BitFlags
    Vector2
    Vector3
    Vector4
    Vec3d
    IVec2
    Rect
    Color
    Quaternion
    TimeSpan
    Curve
    Gradient
    GameplayTag
    TagContainer
    Expression
    Asset
    Entity
    PersistentRef
    Action
    Array
    Map
    Set
    Record
    TaggedUnion
    Custom

    def components : Int32?
      case self
      when Vector2, IVec2                   then 2
      when Vector3, Vec3d                   then 3
      when Vector4, Rect, Color, Quaternion then 4
      end
    end

    def numeric? : Bool
      integer? || float?
    end

    def label : String
      to_s.underscore
    end
  end

  # High-level role of a reflected type.
  enum TypeRole
    Component
    Resource
    Data
    State
    Record
    TaggedUnion

    def label : String
      to_s.underscore
    end
  end

  # Declarative validation / UI hint attached to a `FieldInfo`.
  struct Constraint
    enum Kind
      Range
      Length
      Pattern
      NonEmpty
      Positive
      Normalized
      Step
      Custom
    end

    getter kind : Kind
    getter min : Float64?
    getter max : Float64?
    getter step : Float64?
    getter pattern : String?
    getter name : String?
    getter message : String?

    def initialize(
      @kind : Kind,
      *,
      @min : Float64? = nil,
      @max : Float64? = nil,
      @step : Float64? = nil,
      @pattern : String? = nil,
      @name : String? = nil,
      @message : String? = nil,
    )
    end

    def self.range(min : Number? = nil, max : Number? = nil) : self
      new(Kind::Range, min: min.try(&.to_f64), max: max.try(&.to_f64))
    end

    def self.length(min : Int32? = nil, max : Int32? = nil) : self
      new(Kind::Length, min: min.try(&.to_f64), max: max.try(&.to_f64))
    end

    def self.step(value : Number) : self
      new(Kind::Step, step: value.to_f64)
    end

    def self.non_empty : self
      new(Kind::NonEmpty)
    end

    def self.positive : self
      new(Kind::Positive)
    end

    def self.normalized : self
      new(Kind::Normalized)
    end

    def self.pattern(regex : String, message : String? = nil) : self
      new(Kind::Pattern, pattern: regex, message: message)
    end

    def self.custom(name : String, message : String? = nil) : self
      new(Kind::Custom, name: name, message: message)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "kind", @kind.to_s.underscore
        json.field "min", @min if @min
        json.field "max", @max if @max
        json.field "step", @step if @step
        json.field "pattern", @pattern if @pattern
        json.field "name", @name if @name
        json.field "message", @message if @message
      end
    end
  end

  # Optional fixed-point quantization settings for replicated float fields.
  struct Quantization
    getter min : Float64
    getter max : Float64
    getter bits : Int32

    def initialize(min : Number, max : Number, @bits : Int32 = 16)
      @min = min.to_f64
      @max = max.to_f64
      raise ArgumentError.new("Quantization max must exceed min") unless @min.finite? && @max.finite? && @max > @min
      raise ArgumentError.new("Quantization bits must be in 1..32") unless 1 <= @bits <= 32
    end

    def max_raw : UInt64
      (1_u64 << @bits) - 1_u64
    end

    def encode(value : Float64) : UInt64
      t = ((value - @min) / (@max - @min)).clamp(0.0, 1.0)
      (t * max_raw.to_f64).round.to_u64.clamp(0_u64, max_raw)
    end

    def decode(raw : UInt64) : Float64
      clamped = raw > max_raw ? max_raw : raw
      @min + (clamped.to_f64 / max_raw.to_f64) * (@max - @min)
    end
  end

  # Field visibility rule: either a legacy sibling equality check or a
  # `garnet-expression` boolean predicate evaluated against sibling fields.
  struct VisibilityRule
    getter field : String?
    getter equals : JSON::Any?
    getter expression : String?

    def self.sibling(field : String, equals : JSON::Any) : self
      new(field: field, equals: equals)
    end

    def self.expression(expr : String) : self
      new(expression: expr)
    end

    def initialize(@field : String? = nil, @equals : JSON::Any? = nil, @expression : String? = nil)
    end

    def sibling? : Bool
      !@field.nil?
    end

    def expression? : Bool
      !@expression.nil?
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        if expr = @expression
          json.field "expression", expr
        elsif fld = @field
          json.field "field", fld
          json.field "equals" { @equals.to_json(json) }
        end
      end
    end
  end

  # One variant of a `FieldKind::TaggedUnion`.
  struct VariantInfo
    getter tag : String
    getter type_name : String
    getter fields : Array(FieldInfo)

    def initialize(@tag : String, @type_name : String, @fields : Array(FieldInfo) = [] of FieldInfo)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "tag", @tag
        json.field "type", @type_name
        json.field "fields", @fields
      end
    end
  end

  # Static compile-time reflection metadata for one field of a reflected type.
  class FieldInfo
    getter index : Int32
    getter name : String
    getter key : String
    getter kind : FieldKind
    getter type_name : String
    getter? required : Bool
    getter default : JSON::Any?
    getter label : String
    getter doc : String?
    getter group : String?
    getter units : String?
    getter? read_only : Bool
    getter constraints : Array(Constraint)
    getter visibility : VisibilityRule?
    getter options : Array(String)?
    getter element : FieldInfo?
    getter children : Array(FieldInfo)?
    getter variants : Array(VariantInfo)?
    getter tag_field : String?
    getter reference_type : String?
    getter required_components : Array(String)?
    getter event_slot : String?
    getter custom_type : String?
    getter? replicate : Bool
    getter quantization : Quantization?
    getter authority : Symbol?
    getter? interpolate : Bool
    getter? animate : Bool
    getter? save : Bool
    getter? expose : Bool

    def initialize(
      @index : Int32,
      @name : String,
      @key : String,
      @kind : FieldKind,
      @type_name : String,
      *,
      @required : Bool = true,
      @default : JSON::Any? = nil,
      label : String? = nil,
      @doc : String? = nil,
      @group : String? = nil,
      @units : String? = nil,
      @read_only : Bool = false,
      @constraints : Array(Constraint) = [] of Constraint,
      @visibility : VisibilityRule? = nil,
      @options : Array(String)? = nil,
      @element : FieldInfo? = nil,
      @children : Array(FieldInfo)? = nil,
      @variants : Array(VariantInfo)? = nil,
      @tag_field : String? = nil,
      @reference_type : String? = nil,
      @required_components : Array(String)? = nil,
      @event_slot : String? = nil,
      @custom_type : String? = nil,
      @replicate : Bool = false,
      @quantization : Quantization? = nil,
      @authority : Symbol? = nil,
      @interpolate : Bool = false,
      @animate : Bool = false,
      @save : Bool = false,
      @expose : Bool = true,
    )
      @label = label || @key.tr("_", " ").split(' ').map(&.capitalize).join(' ')
    end

    def minimum : Float64?
      @constraints.find(&.kind.range?).try(&.min)
    end

    def maximum : Float64?
      @constraints.find(&.kind.range?).try(&.max)
    end

    def step : Float64?
      @constraints.find(&.kind.step?).try(&.step)
    end

    # ameba:disable Metrics/CyclomaticComplexity
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "index", @index
        json.field "name", @name
        json.field "key", @key
        json.field "kind", @kind.label
        json.field "type", @type_name
        json.field "required", @required
        json.field "default" { @default.to_json(json) } if @default
        json.field "label", @label
        json.field "doc", @doc if @doc
        json.field "group", @group if @group
        json.field "units", @units if @units
        json.field "read_only", true if @read_only
        json.field "constraints", @constraints unless @constraints.empty?
        json.field "visible_if", @visibility if @visibility
        json.field "options", @options if @options
        json.field "element", @element if @element
        json.field "children", @children if @children
        json.field "variants", @variants if @variants
        json.field "tag_field", @tag_field if @tag_field
        json.field "reference_type", @reference_type if @reference_type
        json.field "required_components", @required_components if @required_components
        json.field "event_slot", @event_slot if @event_slot
        json.field "custom_type", @custom_type if @custom_type
        json.field "replicate", true if @replicate
        json.field "interpolate", true if @interpolate
        json.field "animate", true if @animate
        json.field "save", true if @save
      end
    end
  end

  # Static compile-time reflection descriptor for a reflected Crystal type.
  class TypeInfo
    getter id : String
    getter type_name : String
    getter version : Int32
    getter role : TypeRole
    getter label : String
    getter category : String?
    getter description : String?
    getter? live : Bool
    getter fields : Array(FieldInfo)

    @by_key = {} of String => FieldInfo
    @by_name = {} of String => FieldInfo

    def initialize(
      @id : String,
      @type_name : String,
      @fields : Array(FieldInfo),
      *,
      @version : Int32 = 1,
      @role : TypeRole = TypeRole::Record,
      label : String? = nil,
      @category : String? = nil,
      @description : String? = nil,
      @live : Bool = true,
    )
      raise ArgumentError.new("TypeInfo id must not be empty") if @id.empty?
      raise ArgumentError.new("TypeInfo version must be >= 1") if @version < 1
      @label = label || @id.split('.').last.tr("_", " ").split(' ').map(&.capitalize).join(' ')
      @fields.each do |field|
        @by_key[field.key] = field
        @by_name[field.name] = field
      end
    end

    def field?(key_or_name : String) : FieldInfo?
      @by_key[key_or_name]? || @by_name[key_or_name]?
    end

    def field_index?(key_or_name : String) : Int32?
      field?(key_or_name).try(&.index)
    end

    def replicated_fields : Array(FieldInfo)
      @fields.select(&.replicate?)
    end

    def animated_fields : Array(FieldInfo)
      @fields.select(&.animate?)
    end

    def saved_fields : Array(FieldInfo)
      @fields.select(&.save?)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "id", @id
        json.field "type", @type_name
        json.field "version", @version
        json.field "role", @role.label
        json.field "label", @label
        json.field "category", @category if @category
        json.field "description", @description if @description
        json.field "live", @live
        json.field "fields", @fields
      end
    end
  end

  # Resolved field path pointing to a top-level field index and optional
  # sub-lane index (e.g. `position.x` -> `field_index: 0, lane: 0`).
  record FieldPath, field_index : Int32, lane : Int32 = -1
end
