$:.push File.join(File.dirname(__FILE__), '../lib')
require 'rsip'

include RSIP

def build_tree(file)
  f = File.open(File.expand_path(file))

  tree = CharTree.new

  f.gets

  while line = f.gets
    a = line.strip!.split(',')
    dialcode = a[0]
    inter = a[1].to_f
    intra = a[2].to_f

    tree.insert(dialcode, [inter, intra])
  end

  tree
end

def analyze(output_file, file1, _tree1, tree2)
  out_file = File.open(output_file, 'w')
  f1 = File.open(file1)

  f1.gets

  while line = f1.gets
    a = line.strip!.split(',')

    dialcode = a[0]
    inter1 = a[1].to_f
    intra1 = a[2].to_f
    # digits = Message::Parser.explode_string dialcode
    node = tree2.find dialcode
    inter2 = node.values[0] if node
    intra2 = node.values[1] if node
    out_file.puts [dialcode, inter1, inter2, ((inter2 - inter1).round(6) if inter2), intra1, intra2,
                   ((intra2 - intra1).round(6) if intra2)].join(',')
  end

  out_file.close
end

file1 = File.expand_path ARGV[0]
file2 = File.expand_path ARGV[1]
output_file = File.expand_path ARGV[2]

tree1 = build_tree(file1)
tree2 = build_tree(file2)

analyze output_file, file1, tree1, tree2
