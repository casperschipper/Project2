type t = Atom of string | List of t list
type token = LParen | RParen | Tok of string
val of_string : string -> (t list, string) result
