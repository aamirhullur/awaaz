import Testing

@Suite nonisolated struct CommentLexerTests {
    static func swift(_ text: String) -> [String] {
        CommentLexer.swift(text).comments.map { "\($0.line) \($0.text)" }
    }

    @Test func slashesInAURLAreNotAComment() {
        let comments = CommentLexer.swift(#"let url = "https://example.com/a//b" // ADR 0001 D1"#)
            .comments
        #expect(
            comments == [CodeComment(line: 1, style: .line, text: "// ADR 0001 D1", trailing: true)]
        )
    }

    @Test func rawStringsHoldSlashesAndQuotes() {
        #expect(Self.swift(##"let s = #"a "//" b"# // after"##) == ["1 // after"])
        #expect(Self.swift(###"let s = ##"x "# // y"## + "z""###).isEmpty)
        #expect(Self.swift(##"let s = #"a \#(b) // c"# /* d */"##) == ["1 /* d */"])
    }

    @Test func interpolationHoldsStrings() {
        #expect(
            Self.swift(#"let s = "\(name("//")) and \(a ? "\("/*")" : "b")" // c"#) == ["1 // c"])
        #expect(Self.swift(#"let s = "a\"//b" // c"#) == ["1 // c"])
        #expect(Self.swift(#"let s = "\\" // c"#) == ["1 // c"])
    }

    @Test func aCommentAfterAMultiLineString() {
        let text = #"""
            let s = """
                // not a comment
                /* nor this */ "quoted"
                """ // this one
            let t = 1
            """#
        #expect(Self.swift(text) == ["4 // this one"])
    }

    @Test func rawMultiLineStringsHoldTripleQuotes() {
        let text = ##"""
            let s = #"""
                a """ b // no
                """# /* yes */
            """##
        #expect(Self.swift(text) == ["3 /* yes */"])
    }

    @Test func regexLiteralsAreNotComments() {
        #expect(Self.swift(#"let r = #/a"b\/\/c/# // d"#) == ["1 // d"])
        #expect(Self.swift(#"let r = ##/a/#"b/## // d"#) == ["1 // d"])
        #expect(Self.swift(#"x.wholeMatch(of: /a"b/) // e"#) == ["1 // e"])
        #expect(Self.swift("let half = a / b // f") == ["1 // f"])
    }

    @Test func blockCommentsNest() {
        let text = "/* a /* b */ still a */ let x = 1\nlet y = 2 // z\n"
        #expect(Self.swift(text) == ["1 /* a /* b */ still a */", "2 // z"])
        let multi = "/*\n /* inner\n */\n*/\nlet x = 1 // after\n"
        #expect(Self.swift(multi) == ["1 /*\n /* inner\n */\n*/", "5 // after"])
    }

    @Test func styles() {
        let text = "/// doc\n//// four\n/** docs */\n/**/\n// line\n"
        #expect(
            CommentLexer.swift(text).comments.map(\.style) == [
                .doc, .line, .docBlock, .block, .line,
            ])
    }

    @Test func rawIdentifiersAreNotComments() {
        #expect(Self.swift("@Test func `has // inside`() {} // real") == ["1 // real"])
    }

    @Test func theCodeKeepsNoCommentOrStringText() {
        let code = CommentLexer.swift(##"let s = "{ // }" + #"}"# // { x"##).code
        #expect(!code[0].contains("{") && !code[0].contains("}") && !code[0].contains("//"))
    }

    @Test func python() {
        let text = #"""
            #!/usr/bin/env python3
            """Docstring with # hash."""
            x = "a # b" + 'c # d'  # real
            y = f"{x!r} # e" + r"\" # f"
            s = '''
            # inside triple
            '''  # after
            """#
        #expect(
            CommentLexer.python(text).map { "\($0.line) \($0.style) \($0.text)" } == [
                "1 shebang #!/usr/bin/env python3", "3 hash # real", "7 hash # after",
            ])
    }

    @Test func shell() {
        let text = """
            #!/usr/bin/env bash
            echo "a # b" 'c # d' x#y $# ${#list[@]} \\# # real
            cat <<'EOF'
            # heredoc body
            EOF
            cat <<-TABS
            \t# tabbed body
            \tTABS
            echo "$(printf '%s' "#") # still in quotes"
            cat <<< "x" # here string
            # whole line
            """
        #expect(
            CommentLexer.shell(text).map { "\($0.line) \($0.text)" } == [
                "1 #!/usr/bin/env bash", "2 # real", "10 # here string", "11 # whole line",
            ])
    }

    @Test func heredocDelimitersHoldPunctuation() {
        let text = """
            cat <<EOF-END
            # body
            EOF-END
            # real
            """
        #expect(CommentLexer.shell(text).map { "\($0.line) \($0.text)" } == ["4 # real"])
    }

    @Test func yaml() {
        let text = """
            name: CI # trailing
            # whole
            jobs:
              test:
                steps:
                  - name: "a # b"
                    run: |
                      # shell inside a block
                      echo hi

                      echo again
                  # after block
                  - run: echo 'x # y' # end
            """
        #expect(
            CommentLexer.yaml(text).map { "\($0.line) \($0.trailing) \($0.text)" } == [
                "1 true # trailing", "2 false # whole", "12 false # after block", "13 true # end",
            ])
    }
}
