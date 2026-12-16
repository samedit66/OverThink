import SwiftUI

enum Brand {
  @MainActor static let mark =
    appResources.url(forResource: "Mark", withExtension: "png")
    .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!
  static let violet = Color(red: 0.43, green: 0.14, blue: 0.8)
}

struct Welcome: View {
  let editor: Editor
  private static let quotes = [
    "Меня не интересует, куда вы пришли. Меня интересует, каким путём вы пришли.",
    "Было бы у людей бесконечное количество денег на бесконечное количество токенов Claude, и программисты были бы уже не нужны!",
    "И вы не понимаете, чем ветвление отличается от альтернативы? Предлагаю приёмной комиссии, чтобы она издала приказ — не принимать менее чем со 100 баллами по информатике, раз ЕГЭ такое лёгкое и вы умудрились сдать на 86.",
    "Видно, что молодость. В моих пальцах уже здоровья столько нет, чтобы столько кода писать.",
    "Если бы эта программа была курсовой моего студента, я бы ему даже тройку не поставил.",
    "До Волжского пешком — 4 часа.",
    "Мечтаю, чтобы к компьютерам приделали беговые дорожки. Пока не пробежишь 30 км, компьютер не включится.",
    "Да нормальная у нас погода. Кому погода не нравится — в Магадан.",
    "Я проведу контрольную работу, а затем сожгу ваши работы вместе с авторами этих работ.",
    "Вы должны писать псевдокод, как Пушкин.",
    "Кто следуюс-чий?.. Интересные у вас вес-чи...",
    "Проснётесь вы утром 25 декабря и обнаружите, что физика у вас не сделана, электротехника — не сделана, архитектура ЭВМ — не сделана, программирование — не сделано...",
  ]
  static func nextQuote(excluding previous: String? = nil) -> String {
    quotes.filter { $0 != previous }.randomElement() ?? quotes[0]
  }

  var body: some View {
    VStack(spacing: 12) {
      Image(nsImage: Brand.mark).resizable().scaledToFit()
        .frame(width: 132, height: 132).accessibilityHidden(true)
      Text("Over\(Text("Think").foregroundStyle(Brand.violet))")
        .font(.system(size: 34, weight: .bold)).tracking(-1)
      Text(verbatim: editor.welcomeQuote).font(.title3).lineSpacing(3)
        .multilineTextAlignment(.center).frame(maxWidth: 510).fixedSize(
          horizontal: false, vertical: true)
      Text(verbatim: "— Д. В. Литовкин").foregroundStyle(.secondary)
      HStack(spacing: 10) {
        if editor.project == nil {
          Button(localized("New Project")) { editor.newProject() }.buttonStyle(.borderedProminent)
        } else {
          Button(localized("Add Diagram")) { editor.action = "Diagram" }.disabled(editor.readOnly)
        }
        Button(localized("Open Project…")) { editor.choose() }
      }.controlSize(.large).padding(.top, 12)
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        LinearGradient(
          colors: [.white, Color(white: 0.955)], startPoint: .center, endPoint: .bottom))
  }
}
