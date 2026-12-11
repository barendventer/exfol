# Literal atoms and explicit module wrappers

Status: decided. Literals remain opaque atoms, distinct from modules and relations.
Do not introduce implicit literal-module interfaces, primordial module keys or
literal-module erasure machinery. Future module synthesis need not accommodate
that alternative representation. Existing symbolic-expression protocols are not
changed by this decision.

Programmers may explicitly construct a module around a supplied value or logical
variable and expose operations through its bindings. A standard library may supply
parameterized module constructors for this pattern. For example, the intended
interface could look like:

```text
string("blade").append("runner")
```

This is an illustrative library interface, not a claim that the string wrapper,
append operation or this exact chained-access syntax is implemented. The wrapper
is a module; its underlying string remains an atom. No implicit conversion or
member lookup is added to a bare literal.

Wrapper operations obey ordinary module, scope, refinement and inspection rules.
They do not require open recursion or special literal behavior. Choosing a compact
runtime representation for an explicit wrapper remains an ordinary optimization
that must preserve its observable meaning.
