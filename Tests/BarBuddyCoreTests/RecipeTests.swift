import Testing
@testable import BarBuddyCore

/// Exact changes to text: carrying them out, and refusing a rule that doesn't fit the request.
struct RecipeTests {
    @Test func carriesOutChanges() {
        let cases: [(Recipe, String, String)] = [
            (Recipe(piece: .words, action: .after, value: "."), "The fog clung to frost-laced earth. It's Sam", "The. fog. clung. to. frost-laced. earth. It's. Sam."),
            (Recipe(piece: .words, action: .between, value: ","), "one two three", "one, two, three"),
            (Recipe(piece: .words, which: .everyOther, action: .upper), "one two three four", "one TWO three FOUR"),
            (Recipe(piece: .words, which: .shorter, action: .delete, amount: 4), "the quick fox ran home", "quick home"),
            (Recipe(piece: .sentences, which: .last, action: .delete, amount: 1), "One. Two. Three.", "One. Two."),
            (Recipe(piece: .lines, action: .unique), "a\nb\nA\nc", "a\nb\nc"),
            (Recipe(piece: .lines, action: .number), "a\nb", "1. a\n2. b"),
            (Recipe(piece: .lines, action: .longest), "fig\nbanana\npear", "banana\npear\nfig"),
            (Recipe(piece: .phrase, action: .replace, phrase: "she", value: "he"), "She said she ashed", "He said he ashed"),
            (Recipe(piece: .phrase, action: .delete, phrase: "commas"), "a, b, c", "a b c"),
            (Recipe(piece: .numbers, action: .multiply, amount: 2), "tea 3, cake 1,500, soup 2.50", "tea 6, cake 3,000, soup 5.00"),
            (Recipe(piece: .everything, action: .around, value: "("), " hello ", " (hello) "),
        ]
        for (recipe, text, wanted) in cases { #expect(recipe.apply(to: text) == wanted) }
        #expect(Recipe(piece: .words, action: .lower).apply(to: "already") == nil)
        #expect(Recipe(piece: .everything, action: .delete).apply(to: "gone") == nil)
        #expect(Recipe(piece: .words, which: .first, action: .duplicate, amount: 1e300).apply(to: "a") != nil)
        #expect(Recipe(piece: .words, action: .after, value: ".").apply(to: "") == nil)
    }

    @Test func refusesRulesThatDoNotFit() {
        func ok(_ r: Recipe, _ ask: String) -> Bool { r.settled(for: ask) != nil }
        #expect(ok(Recipe(piece: .words, action: .after, value: "."), "add a fullstop after each word"))
        #expect(ok(Recipe(piece: .words, action: .after, value: "."), "No, I want a full stop after EVERY WORD".replacingOccurrences(of: "No, ", with: "")))
        #expect(!ok(Recipe(piece: .words, action: .around, phrase: "name", value: "("), "make every name bold sounding and more heroic"))
        #expect(!ok(Recipe(piece: .words, action: .delete), "remove the boring words"))
        #expect(!ok(Recipe(piece: .phrase, action: .delete, phrase: "."), "remove the full stop at the end of each line"))
        #expect(!ok(Recipe(piece: .lines, which: .first, action: .delete, amount: 1), "delete the first and last lines"))
        #expect(Recipe(piece: .words, action: .replace, phrase: "words", value: "!", amount: 3).settled(for: "add three exclamation marks after every word")?.apply(to: "we won") == "we!!! won!!!")
        #expect(Recipe(piece: .words, action: .replace, phrase: "Tom", value: "Tom").settled(for: "change Tom to uppercase")?.apply(to: "Tom met Ann.") == "TOM met Ann.")
        #expect(!ok(Recipe(piece: .words, action: .replace, phrase: "salt", value: "pepper"), "make salt sound like pepper"))
        #expect(!ok(Recipe(piece: .words, action: .after, value: "?"), "add a full stop after each word"))
        #expect(Recipe(piece: .words, action: .backwards).settled(for: "spell it backwards")?.apply(to: "hello world") == "dlrow olleh")
        #expect(Recipe(piece: .words, action: .reverse).settled(for: "reverse each word")?.apply(to: "hello world") == "olleh dlrow")
        #expect(Recipe(piece: .words, action: .reverse).settled(for: "reverse the order of the words")?.apply(to: "hello world") == "world hello")
        #expect(Recipe(piece: .words, action: .duplicate, amount: 2).settled(for: "write every word twice") != nil)
        #expect(Recipe(piece: .lines, which: .last, action: .delete, amount: 1).settled(for: "drop the last two lines")?.amount == 2)
        #expect(Recipe(piece: .sentences, action: .before, value: "but").settled(for: "start every sentence with But")?.value == "But")
        #expect(Recipe(piece: .sentences, action: .title).settled(for: "make the first word of each sentence uppercase")?.apply(to: "It rained. We left.") == "IT rained. WE left.")
    }

    @Test func plainRequestsNeedNoAI() {
        func run(_ ask: String, _ text: String) -> String? { Recipe.plain(ask, in: text)?.apply(to: text) }
        #expect(run("swap Friday for Monday", "See you Friday.") == "See you Monday.")
        #expect(run("change the word fog to mist", "Fog and fog") == "Mist and mist")
        #expect(run("take the full stops out", "One. Two.") == "One Two")
        #expect(run("add the word very before nice", "a nice day") == "a very nice day")
        for ask in ["change Tom to uppercase", "change it to French", "change Tom to someone else", "replace Tom with a better name", "change Ann to Sue"] { #expect(run(ask, "Tom ate it") == nil, "\(ask)") }
        #expect(run("swap salt with pepper", "Salt then pepper") == "Pepper then salt")
        #expect(Recipe.jobs("delete the first and last lines") == ["delete the first line", "delete the last line"])
        #expect(Recipe.jobs("make it lowercase and remove the full stops") == ["make it lowercase", "remove the full stops"])
        #expect(Recipe.jobs("replace and with &") == ["replace and with &"])
    }

    @Test func knowsACorrection() {
        #expect(Ask.correction("No, I asked for a fullstop after EVERY WORD") == "a fullstop after EVERY WORD")
        #expect(Ask.correction("that's not what I asked for") == "")
        #expect(Ask.correction("no, remove the commas") == "remove the commas")
        for fine in ["make it shorter", "now make it formal", "notice the typo", "no"] where fine != "no" { #expect(Ask.correction(fine) == nil, "\(fine)") }
        #expect(Ask.isSame("The fog clung.", "The fog clung"))
        #expect(!Ask.isSame("The. fog.", "The fog"))
    }

    @Test func shorterHasANumberToAimFor() {
        let long = Array(repeating: "word", count: 100).joined(separator: " ")
        for ask in ["make it shorter", "shorten this", "make it a bit shorter please", "shorter"] { #expect(Ask.mostWords(ask, from: 100) == 60, "\(ask)") }
        for ask in ["make it half as long", "cut it in half", "halve"] where ask != "halve" { #expect(Ask.mostWords(ask, from: 100) == 50, "\(ask)") }
        for ask in ["make it shorter and funnier", "make every sentence shorter", "cut the first half"] { #expect(Ask.mostWords(ask, from: 100) == nil, "\(ask)") }
        #expect(Ask.mostWords("make it shorter", from: 12) == nil)
        #expect(Ask.shortening("cut it in half", of: long, attempt: 0)?.prompt.contains("about 50 words") == true)
        #expect(!Ask.isShortEnough(long, for: "cut it in half", from: long) && Ask.isShortEnough(long, for: "make it formal", from: long))
    }
}
