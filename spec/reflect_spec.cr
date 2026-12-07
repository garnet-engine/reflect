require "spec"
require "../src/garnet-reflect"

enum ReflectSpecMode
  Idle
  Patrol
  Chase
end

@[Flags]
enum ReflectSpecFlags : UInt32
  Solid
  Trigger
  Flammable
end

@[Garnet::Reflect::Type(id: "spec.box_shape")]
@[Garnet::Reflect::Tag(name: "box")]
struct ReflectBoxShape
  include Garnet::Reflect::Object

  @[Garnet::Reflect::Field(min: 0)]
  getter width : Float32 = 1_f32

  @[Garnet::Reflect::Field(min: 0)]
  getter height : Float32 = 1_f32

  def initialize(@width : Float32 = 1_f32, @height : Float32 = 1_f32)
  end
end

@[Garnet::Reflect::Type(id: "spec.sphere_shape")]
@[Garnet::Reflect::Tag(name: "sphere")]
struct ReflectSphereShape
  include Garnet::Reflect::Object

  @[Garnet::Reflect::Field(min: 0)]
  getter radius : Float32 = 0.5_f32

  def initialize(@radius : Float32 = 0.5_f32)
  end
end

Garnet::Reflect.tagged_union ReflectAttackShape, ReflectBoxShape, ReflectSphereShape, tag_field: "kind"

@[Garnet::Reflect::Type(id: "spec.enemy", version: 2, role: :component, category: "Gameplay")]
struct ReflectEnemy
  include Garnet::Reflect::Object

  @[Garnet::Reflect::Field(min: 0, max: 500, step: 1, replicate: true, animate: true, save: true)]
  getter hp : Int32 = 100

  @[Garnet::Reflect::Field(min: 0, max: 100, replicate: true, quantize: {0, 100, 12}, animate: true)]
  getter speed : Float32 = 12.5_f32

  @[Garnet::Reflect::Field(save: true)]
  getter mode : ReflectSpecMode = ReflectSpecMode::Idle

  @[Garnet::Reflect::Field(save: true)]
  getter flags : ReflectSpecFlags = ReflectSpecFlags::Solid

  @[Garnet::Reflect::Field(save: true)]
  getter resistances : Hash(String, Float32) = {"fire" => 0.5_f32}

  @[Garnet::Reflect::Field]
  getter tags : Set(String) = Set{"boss"}

  @[Garnet::Reflect::Field]
  getter cooldown : Time::Span = 2.5.seconds

  @[Garnet::Reflect::Field(visible_if: "mode == 'chase' && speed > 0")]
  getter enrage : Float32 = 1.5_f32

  @[Garnet::Reflect::Field]
  getter shape : ReflectAttackShape = ReflectAttackShape.new(ReflectSphereShape.new(2_f32))

  @[Garnet::Reflect::Field(asset: "texture")]
  getter icon : String? = nil

  def initialize(
    @hp : Int32 = 100,
    @speed : Float32 = 12.5_f32,
    @mode : ReflectSpecMode = ReflectSpecMode::Idle,
    @flags : ReflectSpecFlags = ReflectSpecFlags::Solid,
    @resistances : Hash(String, Float32) = {"fire" => 0.5_f32},
    @tags : Set(String) = Set{"boss"},
    @cooldown : Time::Span = 2.5.seconds,
    @enrage : Float32 = 1.5_f32,
    @shape : ReflectAttackShape = ReflectAttackShape.new(ReflectSphereShape.new(2_f32)),
    @icon : String? = nil,
  )
  end
end

@[Garnet::Reflect::Type(id: "spec.game_state", role: :resource)]
class ReflectGameState
  include Garnet::Reflect::Object

  @[Garnet::Reflect::Field(save: true, replicate: true)]
  property score : Int32 = 0

  @[Garnet::Reflect::Field(save: true)]
  property? paused : Bool = false

  def initialize(@score : Int32 = 0, @paused : Bool = false)
  end
end

describe Garnet::Reflect do
  it "generates full TypeInfo metadata with rich kinds, constraints, flags, visibility, and tagged unions" do
    info = ReflectEnemy.reflect_type_info
    info.id.should eq("spec.enemy")
    info.version.should eq(2)
    info.role.should eq(Garnet::Reflect::TypeRole::Component)
    info.category.should eq("Gameplay")

    hp = info.field?("hp") || raise "missing hp"
    hp.kind.should eq(Garnet::Reflect::FieldKind::Integer)
    hp.minimum.should eq(0.0)
    hp.maximum.should eq(500.0)
    hp.step.should eq(1.0)
    hp.replicate?.should be_true
    hp.animate?.should be_true
    hp.save?.should be_true

    flags = info.field?("flags") || raise "missing flags"
    flags.kind.should eq(Garnet::Reflect::FieldKind::BitFlags)
    flags.options.should eq(["solid", "trigger", "flammable"])

    res = info.field?("resistances") || raise "missing resistances"
    res.kind.should eq(Garnet::Reflect::FieldKind::Map)
    (res.element || raise "missing map value").kind.should eq(Garnet::Reflect::FieldKind::Float)

    tags = info.field?("tags") || raise "missing tags"
    tags.kind.should eq(Garnet::Reflect::FieldKind::Set)
    (tags.element || raise "missing set elem").kind.should eq(Garnet::Reflect::FieldKind::Text)

    cd = info.field?("cooldown") || raise "missing cooldown"
    cd.kind.should eq(Garnet::Reflect::FieldKind::TimeSpan)

    enrage = info.field?("enrage") || raise "missing enrage"
    vis = enrage.visibility || raise "missing visibility"
    vis.expression?.should be_true
    vis.expression.should eq("mode == 'chase' && speed > 0")

    shape = info.field?("shape") || raise "missing shape"
    shape.kind.should eq(Garnet::Reflect::FieldKind::TaggedUnion)
    shape.tag_field.should eq("kind")
    variants = shape.variants || raise "missing variants"
    variants.map(&.tag).should eq(["box", "sphere"])

    icon = info.field?("icon") || raise "missing icon"
    icon.kind.should eq(Garnet::Reflect::FieldKind::Asset)
    icon.reference_type.should eq("texture")
    icon.required?.should be_false
  end

  it "supports zero-allocation path resolution and direct scalar/pointer reads and writes" do
    hp_path = ReflectEnemy.reflect_resolve_path("hp") || raise "missing hp path"
    speed_path = ReflectEnemy.reflect_resolve_path("speed") || raise "missing speed path"
    cd_path = ReflectEnemy.reflect_resolve_path("cooldown") || raise "missing cooldown path"

    enemy = ReflectEnemy.new(hp: 80, speed: 10_f32)
    enemy.reflect_read_scalar(hp_path.field_index).should eq(80_i64)
    enemy.reflect_read_scalar(speed_path.field_index).should eq(10.0)
    enemy.reflect_read_scalar(cd_path.field_index).as(Float64).should be_close(2.5, 1e-6)

    updated = enemy.reflect_with_scalar(hp_path.field_index, 42.0)
    updated.hp.should eq(42)
    enemy.hp.should eq(80)

    ptr = pointerof(enemy)
    ReflectEnemy.reflect_write_scalar_ptr(ptr, speed_path.field_index, 24.5).should be_true
    enemy.speed.should eq(24.5_f32)

    state = ReflectGameState.new(score: 10, paused: false)
    score_path = ReflectGameState.reflect_resolve_path("score") || raise "missing score"
    state.reflect_set_scalar(score_path.field_index, 99.0).should be_true
    state.score.should eq(99)
  end

  it "round-trips streaming JSON including bitflags, maps, sets, Time::Span, and tagged unions" do
    original = ReflectEnemy.new(
      hp: 250,
      speed: 33.25_f32,
      mode: ReflectSpecMode::Chase,
      flags: ReflectSpecFlags::Solid | ReflectSpecFlags::Flammable,
      resistances: {"fire" => 0.8_f32, "ice" => 0.25_f32},
      tags: Set{"elite", "undead"},
      cooldown: 1.75.seconds,
      enrage: 2.0_f32,
      shape: ReflectAttackShape.new(ReflectBoxShape.new(3_f32, 4_f32)),
      icon: "icons/lich.png"
    )
    json = original.reflect_to_json
    parsed = JSON.parse(json).as_h
    parsed["flags"].as_a.map(&.as_s).should eq(["solid", "flammable"])
    parsed["shape"]["kind"].as_s.should eq("box")
    parsed["shape"]["width"].as_f.should be_close(3.0, 1e-5)

    restored = ReflectEnemy.reflect_from_json(json)
    restored.hp.should eq(250)
    restored.speed.should be_close(33.25_f32, 1e-5_f32)
    restored.mode.should eq(ReflectSpecMode::Chase)
    restored.flags.should eq(ReflectSpecFlags::Solid | ReflectSpecFlags::Flammable)
    restored.resistances.should eq({"fire" => 0.8_f32, "ice" => 0.25_f32})
    restored.tags.should eq(Set{"elite", "undead"})
    restored.cooldown.total_seconds.should be_close(1.75, 1e-6)
    restored.shape.value.should eq(ReflectBoxShape.new(3_f32, 4_f32))
    restored.icon.should eq("icons/lich.png")
  end

  it "supports bitmask binary delta diffing, float quantization, and smallest-three quaternion packing" do
    baseline = ReflectEnemy.new(hp: 100, speed: 10_f32, mode: ReflectSpecMode::Idle)
    current = ReflectEnemy.new(hp: 75, speed: 50_f32, mode: ReflectSpecMode::Chase)

    # Full diff includes hp (bit 0), speed (bit 1), mode (bit 2).
    full_mask = current.reflect_diff_mask(baseline)
    full_mask.should eq(0b111_u64)

    # Replicated-only diff excludes mode (not marked replicate: true).
    rep_mask = current.reflect_diff_mask(baseline, replicated_only: true)
    rep_mask.should eq(0b011_u64)

    writer = Garnet::Reflect::BinaryWriter.new
    current.reflect_write_binary(writer, rep_mask, replicated_only: true)
    bytes = writer.to_slice
    # Compact: 1 byte mask + varint(75) + 2 bytes 12-bit quantized speed!
    bytes.size.should be <= 6

    merged = ReflectEnemy.reflect_read_binary(Garnet::Reflect::BinaryReader.new(bytes), baseline)
    merged.hp.should eq(75)
    merged.speed.should be_close(50_f32, 0.05_f32)
    # Non-replicated mode stays at baseline!
    merged.mode.should eq(ReflectSpecMode::Idle)

    # Full binary round-trip preserves all fields including tagged union & collections.
    full_writer = Garnet::Reflect::BinaryWriter.new
    current.reflect_write_binary(full_writer)
    full_restored = ReflectEnemy.reflect_read_binary(Garnet::Reflect::BinaryReader.new(full_writer.to_slice))
    full_restored.mode.should eq(ReflectSpecMode::Chase)
    full_restored.resistances.should eq(current.resistances)
    full_restored.tags.should eq(current.tags)
    full_restored.shape.value.should eq(current.shape.value)

    # Smallest-three quaternion packing round-trip (up to sign equivalence q == -q).
    qw = Garnet::Reflect::BinaryWriter.new
    angle = 0.9_f32
    qx, qy, qz, qw_val = 0_f32, ::Math.sin(angle * 0.5).to_f32, 0_f32, ::Math.cos(angle * 0.5).to_f32
    qw.write_smallest_three_quat(qx, qy, qz, qw_val)
    qw.to_slice.size.should eq(4)
    rx, ry, rz, rw = Garnet::Reflect::BinaryReader.new(qw.to_slice).read_smallest_three_quat
    dot = (qx * rx + qy * ry + qz * rz + qw_val * rw).abs
    dot.should be_close(1_f32, 1e-3_f32)
  end

  it "registers reflected components and resources in TypeRegistry" do
    registry = Garnet::Reflect::TypeRegistry.new
    registry.register_all
    registry["spec.enemy"].info.role.should eq(Garnet::Reflect::TypeRole::Component)
    registry["spec.game_state"].info.role.should eq(Garnet::Reflect::TypeRole::Resource)
    registry.for_type?(ReflectEnemy).should_not be_nil
    registry.by_role(Garnet::Reflect::TypeRole::Resource).map(&.id).should contain("spec.game_state")

    state = ReflectGameState.new(score: 5, paused: false)
    state.reflect_merge_json(JSON::PullParser.new(%({"score":42})))
    state.score.should eq(42)
    state.paused?.should be_false

    bw = Garnet::Reflect::BinaryWriter.new
    ReflectGameState.new(score: 99, paused: true).reflect_write_binary(bw, 0b10_u64)
    state.reflect_merge_binary(Garnet::Reflect::BinaryReader.new(bw.to_slice))
    state.score.should eq(42)
    state.paused?.should be_true
  end

  it "round-trips TypeInfo through JSON and supports default type IDs and cache resets" do
    original = ReflectEnemy.reflect_type_info
    json = original.to_json
    restored = Garnet::Reflect::TypeInfo.from_json(json)

    restored.id.should eq(original.id)
    restored.type_name.should eq(original.type_name)
    restored.version.should eq(original.version)
    restored.role.should eq(original.role)
    restored.label.should eq(original.label)
    restored.category.should eq(original.category)
    restored.description.should eq(original.description)
    restored.live?.should eq(original.live?)
    restored.fields.size.should eq(original.fields.size)
    restored.to_json.should eq(json)

    # Resetting memoized TypeInfo regenerates a fresh descriptor.
    ReflectEnemy.reset_reflect_type_info!
    regenerated = ReflectEnemy.reflect_type_info
    regenerated.same?(original).should be_false
    regenerated.to_json.should eq(json)
  end
end

struct ReflectDefaultIdSample
  include Garnet::Reflect::Object

  @[Garnet::Reflect::Field(label: "Value")]
  getter value : Int32 = 7

  def initialize(@value = 7)
  end
end

describe "Garnet::Reflect default type ID" do
  it "derives a string ID automatically when @[Reflect::Type(id: ...)] is omitted" do
    info = ReflectDefaultIdSample.reflect_type_info
    info.id.should eq("reflect_default_id_sample")
    info.fields.size.should eq(1)
    info.fields[0].default.should eq(JSON::Any.new(7_i64))
  end
end
