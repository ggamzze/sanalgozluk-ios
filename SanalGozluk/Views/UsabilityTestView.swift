import SwiftUI

struct UsabilityTestView: View {
    @EnvironmentObject var dataStore: DataStore

    @State private var participantCode: String = "K1"
    @State private var answers: [Int] = Array(repeating: 3, count: 10)
    @State private var showSavedAlert: Bool = false

    private var liveScore: Double {
        SUSResponse(participantCode: participantCode, answers: answers).score
    }

    var body: some View {
        NavigationStack {
            Form {
                if let avg = dataStore.averageSUSScore {
                    Section("Özet Sonuç") {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Ortalama SUS Skoru")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.1f / 100", avg))
                                    .font(.title2.bold())
                            }
                            Spacer()
                            Text("\(dataStore.susResponses.count) Katılımcı")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Katılımcı Bilgisi") {
                    TextField("Katılımcı Kodu (ör. K1, K2)", text: $participantCode)
                    HStack {
                        Text("Anlık Skor")
                        Spacer()
                        Text(String(format: "%.1f", liveScore))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(liveScore >= 70 ? .green : (liveScore >= 50 ? .orange : .red))
                    }
                }

                Section("Sistem Kullanılabilirlik Ölçeği (1: Kesinlikle Katılmıyorum — 5: Kesinlikle Katılıyorum)") {
                    ForEach(0..<SUSQuestionnaire.questions.count, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(SUSQuestionnaire.questions[index])
                                .font(.subheadline)
                            HStack(spacing: 8) {
                                ForEach(1...5, id: \.self) { val in
                                    Button {
                                        answers[index] = val
                                    } label: {
                                        Text("\(val)")
                                            .font(.subheadline.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(
                                                answers[index] == val ? Color.blue : Color(.tertiarySystemFill),
                                                in: RoundedRectangle(cornerRadius: 8)
                                            )
                                            .foregroundStyle(answers[index] == val ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    Button {
                        let cleanCode = participantCode.trimmingCharacters(in: .whitespacesAndNewlines)
                        let response = SUSResponse(
                            participantCode: cleanCode.isEmpty ? "Katılımcı" : cleanCode,
                            answers: answers
                        )
                        dataStore.addSUSResponse(response)
                        participantCode = "K\(dataStore.susResponses.count + 1)"
                        answers = Array(repeating: 3, count: 10)
                        showSavedAlert = true
                    } label: {
                        Label("Anket Yanıtını Kaydet", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !dataStore.susResponses.isEmpty {
                    Section("Kayıtlı Anket Yanıtları") {
                        ForEach(dataStore.susResponses) { r in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.participantCode)
                                        .font(.subheadline.weight(.semibold))
                                    Text(r.acceptabilityLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(String(format: "%.1f", r.score))
                                    .font(.headline.monospacedDigit())
                            }
                        }
                        .onDelete(perform: dataStore.deleteSUS)
                    }
                }
            }
            .navigationTitle("Kullanılabilirlik (SUS)")
            .toolbar {
                if !dataStore.susResponses.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(
                            item: dataStore.makeSUSCSV(),
                            preview: SharePreview("sus_kullanilabilirlik_sonuclari.csv")
                        ) {
                            Label("CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .alert("Kaydedildi", isPresented: $showSavedAlert) {
                Button("Tamam", role: .cancel) {}
            } message: {
                Text("Kullanılabilirlik anketi sonucu yerel olarak kaydedildi.")
            }
        }
    }
}
