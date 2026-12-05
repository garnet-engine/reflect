module Garnet::Reflect
  # Type-erased metadata entry registered in a `TypeRegistry`.
  struct TypeEntry
    getter info : TypeInfo
    getter crystal_type_id : Int32
    getter resolve_path : Proc(String, FieldPath?)

    def initialize(@info : TypeInfo, @crystal_type_id : Int32, @resolve_path : Proc(String, FieldPath?))
    end
  end

  # Registry mapping reflected type IDs and Crystal runtime type IDs to their
  # `TypeInfo` descriptors and path resolvers.
  class TypeRegistry
    @by_id = {} of String => TypeEntry
    @by_type_id = {} of Int32 => TypeEntry

    def register(type : T.class) : TypeEntry forall T
      info = T.reflect_type_info
      entry = TypeEntry.new(info, T.crystal_type_id, ->(path : String) { T.reflect_resolve_path(path) })
      @by_id[info.id] = entry
      @by_type_id[entry.crystal_type_id] = entry
      entry
    end

    def [](id : String) : TypeEntry
      @by_id[id]
    end

    def []?(id : String) : TypeEntry?
      @by_id[id]?
    end

    def for_type?(type : T.class) : TypeEntry? forall T
      @by_type_id[T.crystal_type_id]?
    end

    def for_type_id?(crystal_type_id : Int32) : TypeEntry?
      @by_type_id[crystal_type_id]?
    end

    def types : Array(TypeInfo)
      @by_id.values.map(&.info)
    end

    def by_role(role : TypeRole) : Array(TypeInfo)
      @by_id.values.compact_map { |entry| entry.info.role == role ? entry.info : nil }
    end

    # Registers every concrete type in the program that includes
    # `Garnet::Reflect::Object`.
    def register_all : self
      {% begin %}
        {% for type in Garnet::Reflect::Object.includers %}
          {% unless type.abstract? || !type.type_vars.empty? %}
            register({{ type }})
          {% end %}
        {% end %}
      {% end %}
      self
    end
  end
end
