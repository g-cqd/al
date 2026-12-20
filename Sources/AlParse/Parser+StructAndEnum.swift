internal import AlLex

/// `struct` and `enum` declaration parsing helpers.
extension Parser {
    mutating func parseStructDecl(mods: DeclModifiers) throws(ParseError) -> StructDecl {
        let structNode = syntaxBuilder.beginNode(.structDecl, startToken: cursor)
        try expect(.kwStruct, "'struct'")
        let name = try expectIdent("struct name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var typeAliases: [String: TypeExpr] = [:]
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []
        var invariants: [Expr] = []
        while current.kind != .rBrace && current.kind != .eof {
            if isInvariantBlockStart() {
                invariants.append(contentsOf: try parseInvariantBlock())
            } else {
                var memberMods = try parseDeclModifiers()
                if !(try parseStructTypeOrConst(
                    memberMods: &memberMods,
                    ownerIsolation: mods.isolation,
                    typeAliases: &typeAliases,
                    methods: &methods
                )) {
                    try parseStructMemberBody(
                        memberMods: &memberMods,
                        ownerIsolation: mods.isolation,
                        structName: name,
                        fields: &fields,
                        methods: &methods
                    )
                }
            }
            try rejectSemicolon()
        }
        try expect(.rBrace, "'}'")
        if mods.isObservable {
            appendObservableMetadata(
                structName: name,
                visibility: mods.visibility,
                isolation: mods.isolation,
                fields: &fields,
                methods: &methods
            )
        }
        syntaxBuilder.endNode(structNode, endTokenExclusive: cursor, qualifiedName: name)
        return StructDecl(
            visibility: mods.visibility,
            isLinear: mods.isLinear,
            isPacked: mods.isPacked,
            isObservable: mods.isObservable,
            isLocal: mods.isLocal,
            isolation: mods.isolation,
            name: name,
            genericParams: generics,
            conformances: conformances,
            typeAliases: typeAliases,
            fields: fields,
            methods: methods,
            invariants: invariants,
            attributes: mods.attributes
        )
    }

    private mutating func parseStructMemberBody(
        memberMods: inout DeclModifiers,
        ownerIsolation: ActorIsolation,
        structName: String,
        fields: inout [FieldDecl],
        methods: inout [FunctionDecl]
    ) throws(ParseError) {
        switch current.kind {
            case .kwLet, .kwVar:
                let member = try parseStructFieldOrProperty(
                    visibility: memberMods.visibility,
                    isolation: memberMods.isolation == .inherited ? ownerIsolation : memberMods.isolation,
                    structName: structName,
                    attributes: memberMods.attributes
                )
                if let field = member.field { fields.append(field) }
                methods.append(contentsOf: member.accessors)
            case .kwFun:
                if memberMods.isolation == .inherited && ownerIsolation != .inherited {
                    memberMods.isolation = ownerIsolation
                }
                methods.append(try parseFunctionDecl(mods: memberMods))
            default:
                guard isCallableIntroducer() else {
                    throw ParseError(
                        message:
                            "struct members must start with 'let', 'var', 'fun', 'invariant', 'operator', or 'subscript'; found '\(text(current))'",
                        offset: current.offset
                    )
                }
                if memberMods.isolation == .inherited && ownerIsolation != .inherited {
                    memberMods.isolation = ownerIsolation
                }
                methods.append(try parseFunctionDecl(mods: memberMods))
        }
    }

    private struct ObsSynthMeta {
        let structName: String
        let visibility: Visibility
        let isolation: ActorIsolation
    }

    private func appendObservableMetadata(
        structName: String,
        visibility: Visibility,
        isolation: ActorIsolation,
        fields: inout [FieldDecl],
        methods: inout [FunctionDecl]
    ) {
        let meta = ObsSynthMeta(structName: structName, visibility: visibility, isolation: isolation)
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        fields.append(
            FieldDecl(
                visibility: .internal,
                isMutable: true,
                name: "__obs_version",
                type: u64Ty,
                defaultValue: .intLit(0)
            )
        )
        fields.append(
            FieldDecl(
                visibility: .internal,
                isMutable: true,
                name: "__obs_dirty_mask",
                type: u64Ty,
                defaultValue: .intLit(0)
            )
        )
        methods.append(contentsOf: buildObservableMethods(meta: meta))
    }

    private func buildObservableMethods(meta: ObsSynthMeta) -> [FunctionDecl] {
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        let boolTy = TypeExpr.named(name: "bool", args: [])
        let selfP = ParamDecl(
            externalLabel: nil,
            name: "self",
            mode: .borrow,
            type: .named(name: meta.structName, args: []),
            defaultValue: nil
        )
        let mutSelfP = ParamDecl(
            externalLabel: nil,
            name: "self",
            mode: .mut,
            type: .named(name: meta.structName, args: []),
            defaultValue: nil
        )
        let bitP = ParamDecl(externalLabel: "_", name: "bit", mode: .borrow, type: u64Ty, defaultValue: nil)
        let bitExpr = Expr.binary(
            .ne,
            .binary(
                .bitAnd,
                .binary(.shr, .member(base: .ident("self"), name: "__obs_dirty_mask"), .ident("bit")),
                .intLit(1)
            ),
            .intLit(0)
        )
        let verField = Expr.member(base: .ident("self"), name: "__obs_version")
        let maskField = Expr.member(base: .ident("self"), name: "__obs_dirty_mask")
        let changedFn = makeObsMethod(
            meta: meta,
            name: "__obs_field_changed",
            params: [selfP, bitP],
            ret: boolTy,
            spec: obsPureSpec(
                requires: [.binary(.lt, .ident("bit"), .intLit(64))],
                ensures: [.binary(.eq, .ident("result"), bitExpr)]
            ),
            body: BlockExpr(statements: [], trailingExpr: bitExpr)
        )
        let clearFn = makeObsMethod(
            meta: meta,
            name: "__obs_clear_dirty",
            params: [mutSelfP],
            ret: nil,
            spec: obsPureSpec(),
            body: BlockExpr(
                statements: [.memberAssign(target: "self", field: "__obs_dirty_mask", op: .set, value: .intLit(0))],
                trailingExpr: nil
            )
        )
        return [
            obsReader("__get_obs_revision", meta: meta, selfP: selfP, field: verField),
            obsReader("__get_obs_dirty", meta: meta, selfP: selfP, field: maskField),
            obsReader("__obs_revision", meta: meta, selfP: selfP, field: verField),
            obsReader("__obs_dirty", meta: meta, selfP: selfP, field: maskField),
            changedFn,
            clearFn
        ]
    }

    private func obsReader(_ name: String, meta: ObsSynthMeta, selfP: ParamDecl, field: Expr) -> FunctionDecl {
        makeObsMethod(
            meta: meta,
            name: name,
            params: [selfP],
            ret: .named(name: "u64", args: []),
            spec: obsPureSpec(ensures: [.binary(.eq, .ident("result"), field)]),
            body: BlockExpr(statements: [], trailingExpr: field)
        )
    }

    private func obsPureSpec(requires: [Expr] = [], ensures: [Expr] = []) -> SpecBlock {
        SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: requires,
            ensures: ensures,
            invariants: [],
            limits: [],
            proves: []
        )
    }

    private func makeObsMethod(
        meta: ObsSynthMeta,
        name: String,
        params: [ParamDecl],
        ret: TypeExpr?,
        spec: SpecBlock,
        body: BlockExpr
    ) -> FunctionDecl {
        FunctionDecl(
            visibility: meta.visibility,
            isolation: meta.isolation,
            target: nil,
            name: name,
            genericParams: [],
            params: params,
            returnType: ret,
            spec: spec,
            body: body
        )
    }

    private mutating func parseStructTypeOrConst(
        memberMods: inout DeclModifiers,
        ownerIsolation: ActorIsolation,
        typeAliases: inout [String: TypeExpr],
        methods: inout [FunctionDecl]
    ) throws(ParseError) -> Bool {
        if current.kind == .kwType || isIdent("type") || isIdent("typealias") {
            advance()
            let aliasName = try expectIdent("associated type name")
            try expect(.eq, "'='")
            typeAliases[aliasName] = try parseType()
            return true
        }
        if isIdent("const") { throw obsoleteConstError() }
        if let constant = try parseStaticConstant(mods: memberMods) {
            methods.append(constant)
            return true
        }
        if let owner = currentTypeScope,
            let staticProp = try parseStaticComputedProperty(mods: memberMods, ownerName: owner)
        {
            methods.append(staticProp)
            return true
        }
        return false
    }

    mutating func parseStructFieldOrProperty(
        visibility: Visibility,
        isolation: ActorIsolation,
        structName: String,
        attributes: [AttributeDecl] = []
    ) throws(ParseError) -> (field: FieldDecl?, accessors: [FunctionDecl]) {
        let isMut = current.kind == .kwVar
        advance()
        let fieldName = try expectIdent("field name")
        try expect(.colon, "':'")
        let fieldType = try parseType()

        // Computed property: `var name: T [spec { ... }] { ... }` or `var name: T { get ... [set ...] }`
        if isIdent("spec") || current.kind == .lBrace {
            guard isMut else {
                throw ParseError(
                    message: "computed property '\(fieldName)' must be declared with 'var', not 'let'",
                    offset: current.offset
                )
            }
            let accessors = try parseComputedPropertyAccessors(
                meta: ComputedPropertyMeta(
                    visibility: visibility,
                    isolation: isolation,
                    structName: structName,
                    propName: fieldName,
                    propType: fieldType
                )
            )
            return (nil, accessors)
        }

        var defVal: Expr?
        if current.kind == .eq {
            advance()
            defVal = try parseExpr()
        }
        return (
            FieldDecl(
                visibility: visibility,
                isMutable: isMut,
                name: fieldName,
                type: fieldType,
                defaultValue: defVal,
                attributes: attributes
            ),
            []
        )
    }

    mutating func parseEnumDecl(mods: DeclModifiers) throws(ParseError) -> EnumDecl {
        let enumNode = syntaxBuilder.beginNode(.enumDecl, startToken: cursor)
        try expect(.kwEnum, "'enum'")
        let name = try expectIdent("enum name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        var rawType: TypeExpr?
        var conformances: [TypeExpr] = []
        if current.kind == .colon {
            advance()
            let first = try parseType()
            rawType = first
            conformances.append(first)
            while current.kind == .comma {
                advance()
                conformances.append(try parseType())
            }
        }
        try expect(.lBrace, "'{'")
        var cases: [EnumCaseDecl] = []
        var methods: [FunctionDecl] = []

        while current.kind != .rBrace && current.kind != .eof {
            if current.kind == .kwCase {
                cases.append(try parseEnumCase())
            } else {
                let memberMods = try parseDeclModifiers()
                if let constant = try parseStaticConstant(mods: memberMods) {
                    methods.append(constant)
                } else if let staticProp = try parseStaticComputedProperty(mods: memberMods, ownerName: name) {
                    methods.append(staticProp)
                } else if current.kind == .kwVar {
                    advance()
                    let propName = try expectIdent("computed property name")
                    try expect(.colon, "':'")
                    let propType = try parseType()
                    let accessors = try parseComputedPropertyAccessors(
                        meta: ComputedPropertyMeta(
                            visibility: memberMods.visibility,
                            isolation: memberMods.isolation,
                            structName: name,
                            propName: propName,
                            propType: propType
                        )
                    )
                    methods.append(contentsOf: accessors)
                } else {
                    methods.append(try parseFunctionDecl(mods: memberMods))
                }
            }
            try rejectSemicolon()
        }
        try expect(.rBrace, "'}'")
        syntaxBuilder.endNode(enumNode, endTokenExclusive: cursor, qualifiedName: name)
        return EnumDecl(
            isPublic: mods.isPublic,
            isLinear: mods.isLinear,
            isPacked: mods.isPacked,
            name: name,
            genericParams: generics,
            rawType: rawType,
            conformances: conformances,
            cases: cases,
            methods: methods
        )
    }

    private mutating func parseEnumCase() throws(ParseError) -> EnumCaseDecl {
        advance()  // 'case'
        let caseName = try expectIdent("case name")
        var payload: [EnumPayloadField] = []
        var rawVal: Expr?
        if current.kind == .lParen {
            advance()
            while current.kind != .rParen && current.kind != .eof {
                if current.kind == .ident, peek().kind == .colon {
                    let lbl = text(advance())
                    advance()
                    payload.append(EnumPayloadField(label: lbl, type: try parseType()))
                } else {
                    payload.append(EnumPayloadField(label: nil, type: try parseType()))
                }
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.rParen, "')'")
        } else if current.kind == .eq {
            advance()
            rawVal = try parseExpr()
        }
        return EnumCaseDecl(name: caseName, payload: payload, rawValue: rawVal)
    }
}
