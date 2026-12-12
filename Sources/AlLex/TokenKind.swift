/// Token kinds produced by the `al` Stage-1 context-free lexer.
///
/// `>` is never merged into `>>` so `<T>` generic lists and `>>` shift operators require zero
/// lexer-parser feedback.
public enum TokenKind: UInt8, Sendable, Equatable, Hashable {
    case eof = 0

    // 22 hard reserved keywords (all <= 7 ASCII bytes, SWAR u64 dispatch)
    case kwMod
    case kwUse
    case kwPub
    case kwFun
    case kwType
    case kwStruct
    case kwEnum
    case kwCase
    case kwSwitch
    case kwDefault
    case kwLet
    case kwVar
    case kwMut
    case kwIf
    case kwElse
    case kwFor
    case kwReturn
    case kwDefer
    case kwWith
    case kwIn
    case kwAs
    case kwIs

    // Literals & identifiers
    case kwTrue
    case kwFalse
    case ident
    case intLit
    case floatLit
    case charLit
    case stringLit
    case byteStringLit
    case keyPath
    case atTag

    // Delimiters
    case lBrace
    case rBrace
    case lParen
    case rParen
    case lBracket
    case rBracket
    case comma
    case semicolon
    case colon
    case dot
    case hash
    case question

    // Operators
    case lt
    case gt
    case eq
    case eqEq
    case bangEq
    case ltEq
    case gtEq
    case plus
    case minus
    case star
    case slash
    case percent
    case plusWrap
    case minusWrap
    case starWrap
    case plusSat
    case minusSat
    case starSat
    case plusWide
    case caretStar
    case amp
    case ampAmp
    case pipe
    case pipePipe
    case caret
    case tilde
    case bang
    case arrow
    case fatArrow
    case imply
    case equiv
    case dotDot
    case dotDotEq
    case questionQ
    case plusEq
    case minusEq
    case starEq
    case pipeEq
    case ampEq
    case caretEq
    case customOp

    case invalid
}
