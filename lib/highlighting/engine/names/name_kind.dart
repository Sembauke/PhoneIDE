/// What a name in a program stands for, as far as its color is concerned. Each
/// language that has names finds that out in a file of its own next to this one.
library;

enum NameKind {
  /// Not known: the name keeps the color the grammar gives it.
  unknown,
  function,

  /// A class, or anything else that is used as a type.
  type,
  module,

  /// A variable, parameter or attribute.
  variable,

  /// A name that can't get another value, or a member of an enum. In Python,
  /// a variable written in capitals or marked `Final`.
  constant,

  /// In Python, the name in `f(name=value)`.
  argument,

  /// Only in the list of Python's library: another name for a type, like
  /// `threading.Lock`. A type when it is imported, else a variable.
  alias,
}

/// The names in a text, in order. Offsets count from the start of the text.
class NamesInText {
  const NamesInText(this.starts, this.ends, this.kinds);

  final List<int> starts;
  final List<int> ends;
  final List<NameKind> kinds;

  int get length => starts.length;
}

/// The names on a line: where each starts and ends, and the index of its
/// [NameKind], one after another.
typedef LineNames = List<int>;
