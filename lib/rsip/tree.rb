module RSIP
  class Tree
    attr_accessor :root

    def initialize(root = nil)
      @root = root || Node.new('root')
    end

    class Node
      attr_accessor :key, :values, :children, :parent

      def initialize(key, values = [], children = {})
        @key = key
        @values = values
        @children = children
      end

      def add_child(node)
        node.parent = self
        @children[node.key] = node
      end

      def [](key)
        @children[key]
      end

      def []=(key, node)
        node.parent = self
        @children[key] = node
      end

      def add_value(value)
        @values << value
      end

      def has_key?(key)
        @children.has_key?(key)
      end

      def ancestors
        node = self
        ancestors = []

        while node = node.parent
          ancestors << node
        end

        ancestors
      end

      def inspect
        "#<RSIP::Tree::Node:#{object_id} @key=#{@key.inspect} @values=#{@values.inspect}> number_of_children=#{@children.length}"
      end

      def to_s(indent = 0)
        sub_indent = indent + @key.to_s.length
        @key.to_s + @children.map { |_k, v| '-' + v.to_s(sub_indent + 1) }.join("\n" + ' ' * sub_indent)
      end
    end
  end

  class CharTree < Tree
    def initialize(root = nil)
      super
    end

    def insert(string, values)
      chars = string.scan(/./)
      node = @root

      chars.each do |char|
        node[char] = Node.new(char) unless node.has_key?(char)

        node = node[char]
      end

      values.each { |value| node.add_value value }
    end

    def find(string)
      chars = string.scan(/./)
      node = @root

      chars.each do |char|
        if node.has_key?(char)
          node = node[char]
        else
          node = nil
          break
        end
      end

      node
    end
  end
end
