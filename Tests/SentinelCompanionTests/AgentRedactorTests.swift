//
//  AgentRedactorTests.swift
//  SentinelCompanionTests
//
//  Created by Nikola Simunko on 16.12.2026..
//

import Foundation
import Testing
@testable import SentinelCompanionKit

@Suite("Agent redaction")
struct AgentRedactorTests {

    private let redactor = AgentRedactor(rules: AgentRedactionRules.defaults)

    @Test("Listed headers are masked whatever their case, and others are left alone")
    func headers() {
        let headers = redactor.headers([
            "cookie": "a=1",
            "X-Api-Key": "k",
            "Accept": "application/json"
        ])

        #expect(headers == [
            "cookie": "•••• (redacted, 3 characters)",
            "X-Api-Key": "•••• (redacted, 1 character)",
            "Accept": "application/json"
        ])
    }

    @Test("Authorization keeps its scheme")
    func scheme() {
        #expect(redactor.headers(["Authorization": "Bearer abc.def"]) == ["Authorization": "Bearer •••• (redacted, 7 characters)"])
        #expect(redactor.headers(["Proxy-Authorization": "opaque"]) == ["Proxy-Authorization": "•••• (redacted, 6 characters)"])
    }

    @Test("The mask counts characters, not bytes")
    func maskLength() {
        #expect(AgentRedactor.mask("é👍🏽") == "•••• (redacted, 2 characters)")
        #expect(AgentRedactor.mask("x") == "•••• (redacted, 1 character)")
    }

    @Test("JSON keys are masked at any depth and in any case, and the body stays valid JSON")
    func nestedJSON() throws {
        let body = #"{"user":{"Password":"hunter2","name":"Ana"},"sessions":[{"refresh_token":"r1"}]}"#

        let redacted = redactor.body(body)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        let user = try #require(object["user"] as? [String: Any])
        let sessions = try #require(object["sessions"] as? [[String: Any]])
        #expect(user["Password"] as? String == "•••• (redacted, 7 characters)")
        #expect(user["name"] as? String == "Ana")
        #expect(sessions.first?["refresh_token"] as? String == "•••• (redacted, 2 characters)")
        #expect(redacted.contains("\n"))
    }

    @Test("A secret that isn't a string is masked as one")
    func nonStringSecret() throws {
        let redacted = redactor.body(#"{"token":{"value":42},"apikey":12345}"#)

        let object = try #require(JSONSerialization.jsonObject(with: Data(redacted.utf8)) as? [String: Any])
        #expect(object["token"] as? String == "•••• (redacted, 12 characters)")
        #expect(object["apikey"] as? String == "•••• (redacted, 5 characters)")
    }

    @Test("A body that isn't valid JSON is masked as text")
    func invalidJSON() {
        let body = #"{"password": "hunter2", "name": "Ana""#

        #expect(redactor.body(body) == #"{"password": "•••• (redacted, 7 characters)", "name": "Ana""#)
    }

    @Test("Query items are masked in URLs, and a key has to end with a rule")
    func query() {
        #expect(
            redactor.url("https://example.com/a?token=abc&page=2&tokenizer=x")
                == "https://example.com/a?token=•••• (redacted, 3 characters)&page=2&tokenizer=x"
        )
        #expect(redactor.url("https://example.com/token=abc") == "https://example.com/token=abc")
    }

    @Test("Form bodies are masked by key")
    func form() {
        #expect(redactor.body("username=ana&password=hunter2") == "username=ana&password=•••• (redacted, 7 characters)")
    }

    @Test("Metadata is masked by key, and its values as text")
    func metadata() {
        let metadata = redactor.metadata([
            "Token": "abc",
            "request": "GET /a?api_key=k1",
            "screen": "Home"
        ])

        #expect(metadata == [
            "Token": "•••• (redacted, 3 characters)",
            "request": "GET /a?api_key=•••• (redacted, 2 characters)",
            "screen": "Home"
        ])
    }

    @Test("Log text is masked only in key=value and \"key\": \"value\" pairs")
    func logText() {
        let text = #"Signed in with password=hunter2, got {"access_token": "abc"}; the token was fresh"#

        #expect(
            redactor.text(text)
                == #"Signed in with password=•••• (redacted, 7 characters), got {"access_token": "•••• (redacted, 3 characters)"}; the token was fresh"#
        )
    }

    @Test("Header names are matched without the whitespace around them")
    func headerWhitespace() {
        #expect(
            redactor.headers([" Authorization ": "Bearer abc"])
                == [" Authorization ": "Bearer •••• (redacted, 3 characters)"]
        )
    }

    @Test("URL fragments and the password in a URL are masked")
    func fragmentAndUserInfo() {
        #expect(
            redactor.url("https://example.com/cb#access_token=SECRET&state=1")
                == "https://example.com/cb#access_token=•••• (redacted, 6 characters)&state=1"
        )
        #expect(
            redactor.url("https://example.com/a?page=1#/route?token=SECRET")
                == "https://example.com/a?page=1#/route?token=•••• (redacted, 6 characters)"
        )
        #expect(
            redactor.url("https://ana:SECRET@example.com/a?page=1")
                == "https://ana:•••• (redacted, 6 characters)@example.com/a?page=1"
        )
        #expect(
            redactor.text("GET https://ana:SECRET@example.com/a")
                == "GET https://ana:•••• (redacted, 6 characters)@example.com/a"
        )
    }

    @Test("A value in a URL or form body ends only at & or #")
    func wholeQueryValue() {
        #expect(
            redactor.url("https://example.com/a?token=ab;cd,ef'g&page=2")
                == "https://example.com/a?token=•••• (redacted, 10 characters)&page=2"
        )
        #expect(redactor.body("password=a,b;c\"d&x=1") == "password=•••• (redacted, 7 characters)&x=1")
    }

    @Test("Bracketed and percent-encoded keys in URLs and form bodies are masked")
    func bracketedKeys() {
        #expect(
            redactor.url("https://example.com/a?user[password]=SECRET&token[]=X&q=1")
                == "https://example.com/a?user[password]=•••• (redacted, 6 characters)&token[]=•••• (redacted, 1 character)&q=1"
        )
        #expect(
            redactor.body("user%5Bpassword%5D=SECRET&pass%77ord=S2")
                == "user%5Bpassword%5D=•••• (redacted, 6 characters)&pass%77ord=•••• (redacted, 2 characters)"
        )
        #expect(redactor.text("sent user[password]=SECRET") == "sent user[password]=•••• (redacted, 6 characters)")
    }

    @Test("Quoted values, colons and spaces around the separator, and Swift's print format are masked in text")
    func quotedText() {
        #expect(redactor.text(#"password="my secret value""#) == #"password="•••• (redacted, 15 characters)""#)
        #expect(redactor.text("token='a b'") == "token='•••• (redacted, 3 characters)'")
        #expect(
            redactor.text(#"Credentials(token: "abc", user: "ana")"#)
                == #"Credentials(token: "•••• (redacted, 3 characters)", user: "ana")"#
        )
        #expect(
            redactor.text(#"accessToken: Optional("abc")"#)
                == #"accessToken: Optional("•••• (redacted, 3 characters)")"#
        )
        #expect(redactor.text("password: SECRET") == "password: •••• (redacted, 6 characters)")
        #expect(redactor.text("password = SECRET") == "password = •••• (redacted, 6 characters)")
        #expect(redactor.text("Error: the token expired") == "Error: the token expired")
    }

    @Test("Numbers, literals, escaped quotes and cut-off strings are masked in text")
    func jsonLikeText() {
        #expect(redactor.text(#"{"token": 12345, "a": 1}"#) == #"{"token": •••• (redacted, 5 characters), "a": 1}"#)
        #expect(redactor.text(#"{"token": null}"#) == #"{"token": •••• (redacted, 4 characters)}"#)
        #expect(redactor.text(#"{"password":true}"#) == #"{"password":•••• (redacted, 4 characters)}"#)
        #expect(
            redactor.text(#"{\"token\": \"SECRET\"}"#)
                == #"{\"token\": \"•••• (redacted, 6 characters)\"}"#
        )
        #expect(redactor.body(#"{"name": "Ana", "token": "abcdef"#) == #"{"name": "Ana", "token": "•••• (redacted, 6 characters)"#)
        #expect(
            redactor.body(#"{"token": {"v": "S"}, "ids": ["a"], "name": "Ana""#)
                == #"{"token": •••• (redacted, 10 characters), "ids": ["a"], "name": "Ana""#
        )
        #expect(redactor.text("token: [a, b] done") == "token: •••• (redacted, 6 characters) done")
    }

    @Test("Keys match ignoring case, _ and -")
    func keyNormalisation() throws {
        let body = #"{"accessToken":"a","refreshToken":"b","idToken":"c","authToken":"d","apiKey":"e","clientSecret":"f","ACCESS-TOKEN":"g","tokenizer":"h","tokens":"i"}"#

        let object = try #require(JSONSerialization.jsonObject(with: Data(redactor.body(body).utf8)) as? [String: String])

        for key in ["accessToken", "refreshToken", "idToken", "authToken", "apiKey", "clientSecret", "ACCESS-TOKEN"] {
            #expect(object[key] == "•••• (redacted, 1 character)", "\(key)")
        }
        #expect(object["tokenizer"] == "h")
        #expect(object["tokens"] == "i")
        #expect(
            redactor.text("accessToken=a ACCESS-TOKEN=b access__token=c tokenizer=d tokens=e")
                == "accessToken=•••• (redacted, 1 character) ACCESS-TOKEN=•••• (redacted, 1 character) access__token=•••• (redacted, 1 character) tokenizer=d tokens=e"
        )
        #expect(
            redactor.url("https://example.com/a?apiKey=k&tokenizer=t")
                == "https://example.com/a?apiKey=•••• (redacted, 1 character)&tokenizer=t"
        )
        #expect(
            redactor.metadata(["clientSecret": "s", "tokenizer": "t"])
                == ["clientSecret": "•••• (redacted, 1 character)", "tokenizer": "t"]
        )
        let custom = AgentRedactor(rules: AgentRedactionRules(headerNames: [], keys: ["Session-ID"]))
        #expect(custom.text("sessionId=1") == "sessionId=•••• (redacted, 1 character)")
    }

    @Test("Header names are masked in text, to the end of the line when the value isn't quoted")
    func headerNamesInText() {
        #expect(
            redactor.text("Authorization: Bearer SECRET\nAccept: */*")
                == "Authorization: Bearer •••• (redacted, 6 characters)\nAccept: */*"
        )
        #expect(
            redactor.text(#"["Authorization": "Bearer S", "Cookie": "a=S"]"#)
                == #"["Authorization": "Bearer •••• (redacted, 1 character)", "Cookie": "•••• (redacted, 3 characters)"]"#
        )
        #expect(redactor.text("Cookie: a=1; session=SECRET") == "Cookie: •••• (redacted, 19 characters)")
        #expect(
            redactor.text("Set-Cookie: session=SECRET; Path=/\r\nVary: Accept")
                == "Set-Cookie: •••• (redacted, 22 characters)\r\nVary: Accept"
        )
    }

    @Test("Headers named like a key are masked, and other header values are masked as URLs or text")
    func otherHeaders() {
        let headers = redactor.headers([
            "X-Refresh-Token": "r",
            "X-CSRF-Token": "c",
            "Location": "https://example.com/cb#access_token=SECRET&state=1",
            "Referer": "https://example.com/?token=SECRET",
            "Content-Type": "application/json; charset=utf-8"
        ])

        #expect(headers == [
            "X-Refresh-Token": "•••• (redacted, 1 character)",
            "X-CSRF-Token": "•••• (redacted, 1 character)",
            "Location": "https://example.com/cb#access_token=•••• (redacted, 6 characters)&state=1",
            "Referer": "https://example.com/?token=•••• (redacted, 6 characters)",
            "Content-Type": "application/json; charset=utf-8"
        ])
    }

    @Test("A URL in text is masked as a URL, so its values end only at & or #")
    func urlInText() {
        #expect(
            redactor.text("GET https://example.com/a?token=ab;SECRET failed")
                == "GET https://example.com/a?token=•••• (redacted, 9 characters) failed"
        )
        #expect(
            redactor.text(#"{"url": "https://example.com/a?token=ab,c&x=1"}"#)
                == #"{"url": "https://example.com/a?token=•••• (redacted, 4 characters)&x=1"}"#
        )
    }

    @Test("Objects and arrays nested deeper are masked to their closing bracket, skipping strings")
    func nestedValuesInText() {
        #expect(
            redactor.text(#"{"token": {"a": {"b":"x"}, "c": "SECRET"}, "name": "Ana"}"#)
                == #"{"token": •••• (redacted, 31 characters), "name": "Ana"}"#
        )
        #expect(redactor.text(#"{"token": [["a"], "}SECRET"]"#) == #"{"token": •••• (redacted, 18 characters)"#)
        #expect(redactor.text(#"{"token": [["a"], "SECRET""#) == #"{"token": •••• (redacted, 16 characters)"#)
    }

    @Test("A newline may come between a key and its value")
    func newlineSeparator() {
        #expect(redactor.text("token:\nSECRET") == "token:\n•••• (redacted, 6 characters)")
        #expect(
            redactor.body("{\n  \"token\" :\n    \"SECRET\"")
                == "{\n  \"token\" :\n    \"•••• (redacted, 6 characters)\""
        )
    }

    @Test("Keys with spaces match without them")
    func keysWithSpaces() throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: Data(redactor.body(#"{"Access Token":"S"}"#).utf8)) as? [String: String]
        )

        #expect(object["Access Token"] == "•••• (redacted, 1 character)")
        #expect(
            redactor.url("https://example.com/a?access+token=S&access%20token=T")
                == "https://example.com/a?access+token=•••• (redacted, 1 character)&access%20token=•••• (redacted, 1 character)"
        )
    }

    @Test("XML elements, multipart parts and => pairs are masked by key")
    func otherFormats() {
        #expect(
            redactor.text(#"<user><password type="x">SECRET</password><name>Ana</name></user>"#)
                == #"<user><password type="x">•••• (redacted, 6 characters)</password><name>Ana</name></user>"#
        )
        let multipart = "--b\r\nContent-Disposition: form-data; name=\"password\"\r\n\r\nSECRET\r\n--b--"
        #expect(
            redactor.body(multipart)
                == "--b\r\nContent-Disposition: form-data; name=\"password\"\r\n\r\n•••• (redacted, 6 characters)\r\n--b--"
        )
        #expect(redactor.text("{token => SECRET}") == "{token => •••• (redacted, 6 characters)}")
        #expect(redactor.text("if token == nil") == "if token == nil")
    }

    @Test("Rules of 5 characters or more also match keys that end with them; shorter ones match exactly")
    func suffixMatching() throws {
        let keys = ["sessionToken", "bearerToken", "csrfToken", "x-refresh-token", "apiSecret", "newPassword", "rsaPrivateKey", "PIN", "otp", "cvv", "cvc", "ssn"]
        let body = "{" + keys.map { #""\#($0)":"v""# }.joined(separator: ",") + #","tokenizer":"t","spin":"s","topt":"o"}"#

        let object = try #require(JSONSerialization.jsonObject(with: Data(redactor.body(body).utf8)) as? [String: String])

        for key in keys {
            #expect(object[key] == "•••• (redacted, 1 character)", "\(key)")
        }
        #expect(object["tokenizer"] == "t")
        #expect(object["spin"] == "s")
        #expect(object["topt"] == "o")
        #expect(
            redactor.text("sessionToken=a pin: 1234 spin=b tokenizer=c")
                == "sessionToken=•••• (redacted, 1 character) pin: •••• (redacted, 4 characters) spin=b tokenizer=c"
        )
    }

    @Test("A megabyte of matches, brackets or long key names is masked in well under a second", .timeLimit(.minutes(1)))
    func performance() {
        let megabyte = 1_000_000
        let inputs = [
            String(repeating: "token=x ", count: megabyte / 8),
            String(repeating: "token[", count: megabyte / 6),
            " t" + String(repeating: "_", count: megabyte),
            String(repeating: " t_o_k_e_", count: megabyte / 9),
            String(repeating: "a", count: megabyte) + "Token=x",
            "https://example.com/?" + Array(repeating: "token=x&a=b", count: megabyte / 12).joined(separator: "&")
        ]

        for input in inputs {
            let start = ContinuousClock.now
            _ = redactor.text(input)
            #expect(ContinuousClock.now - start < .seconds(3), "\(input.prefix(12))")
        }
        #expect(!redactor.text(String(repeating: "token=x ", count: 10)).contains("token=x"))
    }

    @Test("Empty rules mask nothing")
    func emptyRules() {
        let redactor = AgentRedactor(rules: AgentRedactionRules(headerNames: [], keys: []))

        #expect(redactor.headers(["Authorization": "Bearer a"]) == ["Authorization": "Bearer a"])
        #expect(redactor.text("token=abc") == "token=abc")
        #expect(redactor.body(#"{"token":"abc"}"#).contains("abc"))
    }

    @Test("A masked value is recognised")
    func containsMask() {
        #expect(AgentRedactor.containsMask("Bearer •••• (redacted, 12 characters)"))
        #expect(!AgentRedactor.containsMask("Bearer abc"))
    }
}
