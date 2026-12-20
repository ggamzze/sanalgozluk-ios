# Sanal Gözlük Çerçevesi Deneme Uygulaması (iOS)

**Bilecik Şeyh Edebali Üniversitesi — Bilgisayar Mühendisliği (BM400 Bitirme Çalışması)**
- **Öğrenci:** Gamze GÖNÜLTAŞ (12066114416)
- **Danışman:** Dr. Öğr. Üyesi Burakhan ÇUBUKÇU
- **Dönem:** 2026–2027 Güz Dönemi

## Özellikler
1. **3 Yüz İzleme Yöntemi (Gerçek Zamanlı Geçişli)**
   - **ARKit 3B (Derin Öğrenme / TrueDepth):** `ARFaceTrackingConfiguration` ile 3B yüz ağı, 6-DoF baş pozu, görünmez yüz derinlik maskesi (occlusion) ve ortam ışığı kestirimi.
   - **Vision CNN (Derin Öğrenme / 76 Nokta):** `VNDetectFaceLandmarksRequest` (rev3) ile göz, burun, kontur referans noktaları ve yaw/pitch/roll açıları (TrueDepth olmayan cihazlarda otomatik devreye girer).
   - **CIDetector (Klasik Yaklaşım):** Kaskad/özellik tabanlı göz ve ağız tespiti ile geometrik üçgenleme kullanarak burun köprüsü ve şakak konumlandırma.
2. **6 Farklı Prosedürel 3B Gözlük Çerçevesi**
   - *Optik:* Klasik Dikdörtgen (Siyah Asetat), Yuvarlak Retro (Altın Metal), Köşeli Kristal (Şeffaf Gri)
   - *Güneş:* Aviator (Altın / Koyu Yeşil Cam), Wayfarer (Mat Siyah / Füme Cam), Cat-Eye Bordo
   - Harici dosya gerekmeden SceneKit üzerinde PBR malzemelerle üretilir; istenirse Blender'da hazırlanan `.usdz` dosyaları `SanalGozluk/Resources/Models/` klasörüne eklenebilir.
3. **Bilimsel Kıyaslama (Benchmark) ve Dışa Aktarma**
   - Canlı HUD: **FPS**, **Titreme / Jitter (px ve derece)**, **Yerleştirme Kararlılığı Skoru (%)**, **Ortam Işığı**, **Baş Açısı**.
   - **Yumuşatma (EMA) Filtresi** açılıp kapatılarak filtre etkisinin titremeye katkısı ölçülebilir.
   - Süreli test kaydı (5–60 sn) ile oturumlar kaydedilir, **Swift Charts** ile grafiklenir ve **CSV / JSON** olarak Excel, SPSS veya Python'a aktarılır.
4. **Kullanılabilirlik Testi (SUS Anketi)**
   - Uygulama içinde 10 soruluk Türkçe **System Usability Scale (SUS)** anketi, otomatik 0–100 skor hesabı ve CSV dışa aktarma bulunur.
5. **Kapsam Notu**
   - Yalnızca deneme ve yüz izleme kıyaslama amaçlıdır. Satış, ödeme, sipariş, stok yönetimi, göz muayenesi ve reçete/lens hesaplamaları kapsam dışıdır.

## Kurulum ve Çalıştırma (macOS + Xcode)
> Not: iOS uygulamaları yalnızca macOS üzerinde Xcode ile derlenip iPhone'a yüklenebilir. Harici paket (CocoaPods/SPM) gerekmez; %100 yerel Apple kütüphaneleri kullanır.

1. Bu `.zip` arşivini macOS bilgisayarınızda açın.
2. `SanalGozluk.xcodeproj` dosyasına çift tıklayarak Xcode 15+ ile açın.
   *(Alternatif olarak XcodeGen kuruluysa terminalde `xcodegen generate` komutunu çalıştırabilirsiniz.)*
3. Sol panelde `SanalGozluk` projesine → **Signing & Capabilities** sekmesine gidin ve kendi Apple Developer / Personal Team hesabınızı seçin.
4. `Product Bundle Identifier` değerini benzersiz bir adla (ör. `tr.edu.bilecik.sanalgozluk.gamze`) güncelleyin.
5. Gerçek bir **iPhone** bağlayın (ARKit TrueDepth 3B için Face ID'li iPhone önerilir; diğer modellerde Vision CNN ve Klasik CIDetector sorunsuz çalışır) ve **Run (⌘R)** tuşuna basın.

## Blender'dan Özel `.usdz` Çerçeve Ekleme
1. Gözlük modelinizi metre cinsinden (`X`: ~0.142 m genişlik) Blender'da hazırlayıp `.usdz` olarak dışa aktarın.
2. Dosyayı Xcode'da `SanalGozluk/Resources/Models/` grubuna sürükleyip **Copy items if needed** seçeneğini işaretleyin.
3. `SanalGozluk/Models/EyeglassModel.swift` içindeki ilgili modelin `usdzFilename` alanına dosya adını (ör. `"aviator_custom.usdz"`) yazın.

## Proje Dosya Yapısı
```
SanalGozluk/
├── SanalGozluk.xcodeproj/
│   └── project.pbxproj
├── project.yml
├── README.md
└── SanalGozluk/
    ├── Info.plist
    ├── App/
    │   └── SanalGozlukApp.swift
    ├── Models/
    │   ├── EyeglassModel.swift
    │   └── TrackingModels.swift
    ├── Services/
    │   ├── CameraAndTrackingEngine.swift
    │   ├── GlassesNodeBuilder.swift
    │   └── DataStore.swift
    ├── Views/
    │   ├── CameraPreviewViews.swift
    │   ├── TryOnView.swift
    │   ├── BenchmarkView.swift
    │   ├── UsabilityTestView.swift
    │   └── AboutView.swift
    └── Resources/
        ├── Assets.xcassets/
        └── Models/
```
