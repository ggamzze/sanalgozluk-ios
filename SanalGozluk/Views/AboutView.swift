import SwiftUI
import ARKit

struct AboutView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Proje Künyesi") {
                    LabeledContent("Üniversite", value: "Bilecik Şeyh Edebali Üni.")
                    LabeledContent("Bölüm", value: "Bilgisayar Mühendisliği")
                    LabeledContent("Öğrenci", value: "Gamze GÖNÜLTAŞ")
                    LabeledContent("Öğrenci No", value: "12066114416")
                    LabeledContent("Danışman", value: "Dr. Öğr. Üyesi Burakhan ÇUBUKÇU")
                    LabeledContent("Dönem", value: "2026–2027 Güz")
                }

                Section("Cihaz Sensör Durumu") {
                    HStack {
                        Text("ARKit TrueDepth Yüz İzleme")
                        Spacer()
                        Label(
                            ARFaceTrackingConfiguration.isSupported ? "Destekleniyor" : "Yok (Vision Aktif)",
                            systemImage: ARFaceTrackingConfiguration.isSupported ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ARFaceTrackingConfiguration.isSupported ? .green : .orange)
                    }
                }

                Section("Kıyaslanan Yüz İzleme Yöntemleri") {
                    ForEach(TrackingMethod.allCases) { method in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(method.fullTitle)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(method.shortBadge)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.14), in: Capsule())
                            }
                            Text(method.approachSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                    }
                }

                Section("Kapsam ve Sınırlılıklar") {
                    Text("Bu uygulama yalnızca sanal optik ve güneş gözlüğü çerçevesi deneme ile yüz izleme yöntemlerinin aynı koşullar altında bilimsel olarak kıyaslanması amacıyla geliştirilmiştir.")
                        .font(.subheadline)
                    Text("Satış, ödeme, sipariş, stok yönetimi, göz muayenesi, numara/reçete ve lens hesaplamaları kapsam dışındadır.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Blender / .usdz Model Ekleme") {
                    Text("Projedeki 6 çerçeve SceneKit ile prosedürel olarak 3B üretilir. Blender'da modellediğiniz .usdz dosyalarını Resources/Models/ klasörüne ekleyip EyeglassModel.swift içindeki usdzFilename alanına dosya adını yazarak doğrudan kullanabilirsiniz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Hakkında")
        }
    }
}
