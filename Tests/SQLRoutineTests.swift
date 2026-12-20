import Foundation

@main struct SQLRoutineTests {
    static func main() {
        func blocks(_ sql: String) -> [FoldBlock] {
            FoldBlock.parse(sql, language: .sql, tokens: SyntaxHighlighter.tokens(in: sql, language: .sql))
        }
        func match(_ sql: String, _ needle: String, reverse: Bool = false) -> SQLColumnHighlighter.Match? {
            let caret = (sql as NSString).range(of: needle).location
            precondition(caret != NSNotFound)
            return SQLColumnHighlighter.match(sql, position: caret, allowValue: reverse)
        }
        for sep in ["\n","\r","\r\n"] {
            let sql = [
                "SELECT '🙂';", "CREATE OR REPLACE FUNCTION f(a text DEFAULT $$x;y$$) RETURNS void",
                "AS /* body */ $fn$", "BEGIN", "  FOR rec IN", "    SELECT * FROM src", "  LOOP",
                "    -- INSERT INTO bogus (ignored) VALUES (0);",
                "    INSERT INTO target (id, content) VALUES (1, $txt$中文;,) BEGIN$txt$), (2, '尾');",
                "  END LOOP;", "END;", "$fn$ LANGUAGE plpgsql;",
                "DO $$BEGIN", "  INSERT INTO t (other) VALUES (7);", "END;$$;",
                "SELECT 42;"
            ].joined(separator: sep)
            let ns = sql as NSString
            let tokens = SyntaxHighlighter.tokens(in: sql, language: .sql)
            let words = tokens.filter { $0.kind == .keyword }.map { ns.substring(with: $0.range) }
            precondition(words.filter { $0 == "INSERT" }.count == 2 && words.filter { $0 == "BEGIN" }.count == 2)
            let tree = blocks(sql)
            for (a,b) in [(2,11),(3,10),(4,9),(12,14)] {
                precondition(tree.contains { $0.line == a && $0.last == b }, "\(tree)")
            }
            let hit = match(sql, "content")!
            precondition(hit.values.map { ns.substring(with: $0) } == ["$txt$中文;,) BEGIN$txt$", "'尾'"])
            precondition(match(sql, "中文", reverse: true)?.column == hit.column)
            precondition(match(sql, "ignored") == nil)
            precondition(match(sql, "other")?.values == [ns.range(of: "7")])
            let a = ns.range(of: "(1,").location, b = ns.range(of: "), (2").location
            precondition(BracketMatching.match(in: sql, at: a, language: .sql)?.location == b)
            precondition(BracketMatching.match(in: sql, at: b, language: .sql)?.location == a)
        }
        let insert = "INSERT INTO t (alpha) VALUES (123);"
        for sql in ["CREATE PROCEDURE p() LANGUAGE SQL AS $$" + insert + "$$;",
                    "CREATE FUNCTION f() RETURNS int AS $$" + insert + "$$ LANGUAGE 'sql';",
                    "DO LANGUAGE plpgsql $body$" + insert + "$body$;",
                    "DO $$" + insert + "$$ LANGUAGE plpgsql;"] {
            precondition(match(sql, "alpha")?.values == [(sql as NSString).range(of: "123")])
        }
        for sql in ["SELECT $$" + insert + "$$;", "DO $$" + insert + "$$ LANGUAGE plpython3u;",
                    "CREATE FUNCTION f() RETURNS text AS $$" + insert + "$$ LANGUAGE plpython3u;",
                    "CREATE VIEW v AS SELECT $$" + insert + "$$;", "DO $tag$" + insert + "$bad$;"] {
            precondition(match(sql, "alpha") == nil)
            precondition(!SyntaxHighlighter.tokens(in: sql, language: .sql).contains {
                $0.kind == .keyword && (sql as NSString).substring(with: $0.range) == "INSERT"
            })
        }
        precondition(blocks("FOREACH item IN ARRAY items\nLOOP\n NULL;\nEND LOOP;").map(\.line) == [0])
        precondition(blocks("FOR item IN (SELECT 1)\nDO\n SELECT item;\nEND FOR;").map(\.line) == [0])
        precondition(blocks("DO $$\nBEGIN\n$$;\nEND;").map(\.last) == [2])
    }
}
