import SenseDiveCore
import Testing

@Test func spokenTextReplacesOnlyWhatIsNotFinal() {
    var spoken = SpokenText()
    #expect(spoken.text.isEmpty)
    for part in ["Dün", "Dün akşam"] { spoken.add(part, isFinal: false) }
    #expect(spoken.text == "Dün akşam")
    spoken.add("Dün akşam toplandık", isFinal: true)
    spoken.add(" sence", isFinal: false)
    #expect(spoken.text == "Dün akşam toplandık sence")
    spoken.add(" sence ne yapmalıyım", isFinal: true)
    #expect(spoken.text == "Dün akşam toplandık sence ne yapmalıyım")
    spoken.add(" ", isFinal: true)
    #expect(spoken.text == "Dün akşam toplandık sence ne yapmalıyım")
}

@Test func spokenTextFollowsWhatWasTyped() {
    #expect(SpokenText.join("Şunu çevir: ", "iyi günler") == "Şunu çevir: iyi günler")
    #expect(SpokenText.join("", " iyi günler ") == "iyi günler")
    #expect(SpokenText.join("Yazılan", "") == "Yazılan")
}
