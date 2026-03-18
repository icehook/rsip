module RSIP
  # Generic n-ary tree data structure used for prefix-based routing and pricing lookups.
  #
  # Each node holds a key, a list of values, and a map of child nodes.
  # {CharTree} is a specialized subclass that inserts and finds nodes
  # character-by-character, forming a trie for efficient prefix matching.
  class Tree
    # @return [Node] root node of the tree
    attr_accessor :root

    # @param root [Node, nil] optional root node; creates a default root node when nil
    def initialize(root = nil)
      @root = root || Node.new('root')
    end

    # A single node in the tree.
    class Node
      # @return [String, Object] the key identifying this node
      # @return [Array] values stored at this node
      # @return [Hash{String => Node}] child nodes keyed by their key
      # @return [Node, nil] parent node, or nil for the root
      attr_accessor :key, :values, :children, :parent

      # @param key [String, Object] node key
      # @param values [Array] initial values (default: empty)
      # @param children [Hash] initial children map (default: empty)
      def initialize(key, values = [], children = {})
        @key = key
        @values = values
        @children = children
      end

      # Adds a child node, setting its parent to self.
      # @param node [Node] child node to add
      # @return [Node] the added node
      def add_child(node)
        node.parent = self
        @children[node.key] = node
      end

      # Returns the child node with the given key, or nil.
      # @param key [String, Object] child key
      # @return [Node, nil]
      def [](key)
        @children[key]
      end

      # Sets a child node, setting its parent to self.
      # @param key [String, Object] child key
      # @param node [Node] child node
      # @return [Node]
      def []=(key, node)
        node.parent = self
        @children[key] = node
      end

      # Appends a value to this node's values list.
      # @param value [Object] value to append
      # @return [Array]
      def add_value(value)
        @values << value
      end

      # Returns true when this node has a child with the given key.
      # @param key [String, Object] child key
      # @return [Boolean]
      def has_key?(key)
        @children.has_key?(key)
      end

      # Returns all ancestor nodes ordered from nearest to farthest (root last).
      # @return [Array<Node>]
      def ancestors
        node = self
        ancestors = []

        while node = node.parent
          ancestors << node
        end

        ancestors
      end

      # @return [String] debug-friendly representation
      def inspect
        "#<RSIP::Tree::Node:#{object_id} @key=#{@key.inspect} @values=#{@values.inspect}> number_of_children=#{@children.length}"
      end

      # Returns a human-readable tree string representation.
      # @param indent [Integer] current indentation level (used internally by recursion)
      # @return [String]
      def to_s(indent = 0)
        sub_indent = indent + @key.to_s.length
        @key.to_s + @children.map { |_k, v| '-' + v.to_s(sub_indent + 1) }.join("\n" + ' ' * sub_indent)
      end
    end
  end

  # A character-keyed trie built on top of {Tree}.
  # Supports O(n) insertion and exact prefix lookup by decomposing strings
  # character-by-character into the tree structure.
  # Commonly used for SIP routing prefix tables and LCR (Least Cost Routing) lookups.
  class CharTree < Tree
    # @param root [Node, nil] optional root node
    def initialize(root = nil)
      super
    end

    # Inserts a string into the trie, associating +values+ with the terminal node.
    # Creates intermediate nodes as needed for each character of +string+.
    #
    # @param string [String] the string to insert (e.g., a dial prefix like "1800")
    # @param values [Array] values to associate with the terminal node
    # @return [void]
    def insert(string, values)
      chars = string.scan(/./)
      node = @root

      chars.each do |char|
        node[char] = Node.new(char) unless node.has_key?(char)

        node = node[char]
      end

      values.each { |value| node.add_value value }
    end

    # Finds the terminal node for the given string by walking the trie character by character.
    # Returns nil when the string does not have a complete match in the trie.
    #
    # @param string [String] string to look up
    # @return [Node, nil] terminal node when found, nil when no match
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
