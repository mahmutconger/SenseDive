import Testing
import SenseDiveCore

@Test(arguments: [
    ("Toplantı 25.12.2026 tarihinde.", "Toplantı 25 Aralık 2026 tarihinde."),
    ("Son gün 01.02.2026’da.", "Son gün 1 Şubat 2026’da."),
    ("Toplantı saat 14.30’da.", "Toplantı saat 14 30’da."),
    ("Saat 09:00 uygun.", "Saat 9 uygun."),
    ("Fiyatı 1.250,50 TL.", "Fiyatı 1250 lira 50 kuruş."),
    ("Kira 12.000 TL oldu.", "Kira 12000 lira oldu."),
    ("Borç 5,00 TL.", "Borç 5 lira."),
    ("₺50 kaldı.", "50 lira kaldı."),
    ("Oran %12,5 arttı.", "Oran yüzde 12,5 arttı."),
    ("Pil 80% dolu.", "Pil yüzde 80 dolu."),
    ("Nüfus 85.372.377 kişi.", "Nüfus 85372377 kişi."),
    ("Hava -5 derece.", "Hava eksi 5 derece."),
    ("Hesap -250 TL.", "Hesap eksi 250 lira."),
    ("Mesafe 5 km.", "Mesafe 5 kilometre."),
    ("Paket 2,5 kg geldi.", "Paket 2,5 kilogram geldi."),
    ("Ev 120 m² büyüklükte.", "Ev 120 metrekare büyüklükte."),
    ("Hız 90 km/sa oldu.", "Hız saatte 90 kilometre oldu."),
    ("Su 100°C sıcaklıkta kaynar.", "Su 100 derece sıcaklıkta kaynar."),
    ("Prof. Dr. Ayşe Işık geldi.", "Profesör Doktor Ayşe Işık geldi."),
    ("Elma, armut vb. meyveler.", "Elma, armut ve benzeri meyveler."),
    ("Elma, armut vb. Sonra süt.", "Elma, armut ve benzeri. Sonra süt."),
    ("M.Ö. 500 yılında.", "milattan önce 500 yılında."),
    ("19. yy. sonunda.", "19. yüzyıl sonunda."),
    ("Ali & Veli geldi.", "Ali ve Veli geldi.")
])
func spokenForm(_ text: String, _ expected: String) {
    #expect(SpeechText.spoken(text) == expected)
}
@Test(arguments: [
    "Ödeme yapılmadı.", "Bu doğru değil, gelmeyecek.", "Sürüm v2.1.0 çıktı.", "Adres 192.168.1.1 olarak kaldı.",
    "Pi sayısı 3,14 ile 3.15 arasında.", "2020-2021 sezonu bitti.", "100 TL’ye aldım.", "5 km’lik yol.",
    "Tarih 32.13.2026 geçersiz.", "Saat 25.30 yanlış."
])
func unclearFormsStay(_ text: String) {
    #expect(SpeechText.spoken(text) == text)
}
@Test func sentencesKeepTheText() {
    let text = "Birinci cümle. 19. yüzyılda başladı! A. Kemal sordu mu? Evet."
    let parts = SpeechText.sentences(text)
    #expect(parts.joined() == text)
    #expect(parts == ["Birinci cümle. ", "19. yüzyılda başladı! ", "A. Kemal sordu mu? ", "Evet."])
    #expect(SpeechText.sentences("Noktasız metin") == ["Noktasız metin"])
}
