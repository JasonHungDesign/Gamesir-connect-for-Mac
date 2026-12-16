import Foundation
import SwiftUI

/// 驱动原生自带的多语言字典 —— 直接从 GameSir Connect 前端抽出来，不自己编文案。
/// 默认简体中文（Jason 要求）；切到其它语言后整份界面立即刷新。
final class L10n: ObservableObject {
    static let shared = L10n()

    struct Language: Identifiable, Hashable {
        let code: String       // 字典 key（zh / en / ja ...）
        let native: String     // 语言选择器里显示的名字（照抄驱动）
        var id: String { code }
    }

    /// 驱动 LanguageSelector 里的 12 种，顺序也一致。
    static let languages: [Language] = [
        .init(code: "zh", native: "简体中文"),
        .init(code: "en", native: "ENGLISH"),
        .init(code: "fr", native: "Français"),
        .init(code: "de", native: "Deutsch"),
        .init(code: "es", native: "Español"),
        .init(code: "it", native: "Italiano"),
        .init(code: "ja", native: "日本語"),
        .init(code: "ko", native: "한국인"),
        .init(code: "pt", native: "Português"),
        .init(code: "pl", native: "Polski"),
        .init(code: "ru", native: "Русский язык"),
        .init(code: "ar", native: "العربية"),
    ]

    @Published var code: String {
        didSet { UserDefaults.standard.set(code, forKey: "GameSirPad.language") }
    }

    private var dict: [String: [String: String]] = [:]

    /// 少量驱动字典没覆盖、但界面里确实存在的文案（英文以驱动用词为准）。
    private let extras: [String: [String: String]] = [
        "Gamepad test": ["zh": "按键测试", "en": "Gamepad Test"],
        "Test instruction": ["zh": "按下改过的实体键，查看它实际输出的按键。", "en": "Press a remapped button to see what the controller sends."],
        "Test idle": ["zh": "未检测到可测试的手柄", "en": "No controller detected"],
        "Test wired Xbox only": ["zh": "请通过 USB 数据线连接手柄并切到 Xbox 模式", "en": "Connect the controller by USB and select Xbox mode"],
        "Test waiting": ["zh": "正在等待首个输入报告", "en": "Waiting for the first input report"],
        "Test retry": ["zh": "重新连接", "en": "Reconnect"],
        "Test stream unavailable": ["zh": "未能开启输入报告，请重新连接手柄", "en": "Could not start input reports. Reconnect the controller."],
        "Test mapped source": ["zh": "手柄映射后输出", "en": "Mapped controller output"],
        "Test system source": ["zh": "macOS 游戏输入", "en": "macOS game input"],
        "Test buttons": ["zh": "按键输出", "en": "Button output"],
        "Test recent": ["zh": "最近按下", "en": "Recent presses"],
        "Test no presses": ["zh": "按下手柄上的任意按键", "en": "Press any controller button"],
        "Test clear": ["zh": "清空", "en": "Clear"],
        "Test left stick": ["zh": "左摇杆", "en": "Left stick"],
        "Test right stick": ["zh": "右摇杆", "en": "Right stick"],
        "Dashboard": ["zh": "总览", "en": "Dashboard", "fr": "Tableau de bord", "de": "Übersicht",
                      "es": "Panel", "it": "Panoramica", "ja": "ダッシュボード", "ko": "대시보드",
                      "pt": "Painel", "pl": "Pulpit", "ru": "Панель", "ar": "لوحة التحكم"],
        "Mapping": ["zh": "映射", "en": "Mapping", "fr": "Mapping", "de": "Zuordnung",
                    "es": "Asignación", "it": "Mappatura", "ja": "マッピング", "ko": "매핑",
                    "pt": "Mapeamento", "pl": "Mapowanie", "ru": "Привязка", "ar": "التعيين"],
        "Trigger Mode": ["zh": "触发方式", "en": "Trigger Mode", "fr": "Mode de déclenchement",
                         "de": "Auslösemodus", "es": "Modo de disparo", "it": "Modalità di attivazione",
                         "ja": "トリガーモード", "ko": "트리거 모드", "pt": "Modo de gatilho",
                         "pl": "Tryb wyzwalania", "ru": "Режим срабатывания", "ar": "وضع التفعيل"],
        "Hold": ["zh": "按住生效", "en": "Press and hold", "fr": "Maintenir", "de": "Halten",
                 "es": "Mantener", "it": "Tieni premuto", "ja": "押している間", "ko": "길게 누르기",
                 "pt": "Segurar", "pl": "Przytrzymaj", "ru": "Удерживать", "ar": "استمر بالضغط"],
        "Toggle": ["zh": "按一下切换", "en": "Toggle", "fr": "Basculer", "de": "Umschalten",
                   "es": "Alternar", "it": "Alterna", "ja": "押すたび切替", "ko": "누를 때마다 전환",
                   "pt": "Alternar", "pl": "Przełącz", "ru": "Переключение", "ar": "تبديل"],
        "Solid Color": ["zh": "单色", "en": "Solid Color", "fr": "Couleur unie", "de": "Einfarbig",
                        "es": "Color sólido", "it": "Colore solido", "ja": "単色", "ko": "단색",
                        "pt": "Cor sólida", "pl": "Jednolity", "ru": "Однотонный", "ar": "لون ثابت"],
        "Breathing": ["zh": "呼吸", "en": "Breathing", "fr": "Respiration", "de": "Atmen",
                      "es": "Respiración", "it": "Respirazione", "ja": "ブリージング", "ko": "호흡",
                      "pt": "Respiração", "pl": "Oddychanie", "ru": "Дыхание", "ar": "تنفس"],
        "Rainbow": ["zh": "彩虹", "en": "Rainbow", "fr": "Arc-en-ciel", "de": "Regenbogen",
                    "es": "Arcoíris", "it": "Arcobaleno", "ja": "レインボー", "ko": "무지개",
                    "pt": "Arco-íris", "pl": "Tęcza", "ru": "Радуга", "ar": "قوس قزح"],
        "Color Preview": ["zh": "色块预览", "en": "Color Preview", "fr": "Aperçu de couleur",
                          "de": "Farbvorschau", "es": "Vista previa", "it": "Anteprima colore",
                          "ja": "カラー予覧", "ko": "색상 미리보기", "pt": "Prévia da cor",
                          "pl": "Podgląd koloru", "ru": "Предпросмотр", "ar": "معاينة اللون"],
        "No stick data": ["zh": "未从手柄读到摇杆参数，改动只会留在界面",
                          "en": "No stick data from pad — changes stay in the UI only",
                          "fr": "Aucune donnée de stick — modifications uniquement dans l'interface",
                          "de": "Keine Stick-Daten — Änderungen nur in der Oberfläche",
                          "es": "Sin datos de stick — cambios solo en la interfaz",
                          "it": "Nessun dato stick — modifiche solo nell'interfaccia",
                          "ja": "スティック値を取得できません — 変更は画面のみ",
                          "ko": "스틱 값을 읽지 못했습니다 — 변경은 화면에만 적용",
                          "pt": "Sem dados do stick — alterações apenas na interface",
                          "pl": "Brak danych gałki — zmiany tylko w interfejsie",
                          "ru": "Нет данных стика — изменения только в интерфейсе",
                          "ar": "لا توجد بيانات العصا — التغييرات في الواجهة فقط"],
        "No trigger data": ["zh": "未从手柄读到扳机参数，改动只会留在界面",
                            "en": "No trigger data from pad — changes stay in the UI only"],
        "No motion data": ["zh": "未从手柄读到体感参数，改动只会留在界面",
                           "en": "No motion data from pad — changes stay in the UI only"],
        "No vibration data": ["zh": "未从手柄读到震动档位，改动只会留在界面",
                              "en": "No vibration data from pad — changes stay in the UI only"],
        "No light data": ["zh": "未从手柄读到灯光参数，改动只会留在界面",
                          "en": "No light data from pad — changes stay in the UI only"],
        "Vibe tip": ["zh": "打开后轻震一下，确认强度和档位对得上。",
                     "en": "Turn on for a short rumble to check the level."],
        "Original": ["zh": "原样", "en": "Original", "fr": "Original", "de": "Original",
                     "es": "Original", "it": "Originale", "ja": "変更なし", "ko": "변경 없음",
                     "pt": "Original", "pl": "Oryginał", "ru": "Без изменений", "ar": "الأصلي"],
        "As-is": ["zh": "原样（不映射）", "en": "As-is (no mapping)"],
        "Shift slot": ["zh": "Shift 档", "en": "Shift Layer"],
        "Shift slot tip": ["zh": "Shift 档（临时切换）", "en": "Shift Layer (temporary)"],
        "Add combo": ["zh": "组合键", "en": "Add Combo"],
        "Apply": ["zh": "写入手柄", "en": "Apply to Pad"],
        "Up to date": ["zh": "已是最新", "en": "Up to date"],
        "Demo mode": ["zh": "演示模式", "en": "Demo Mode"],
        "Click or drag": ["zh": "点击 / 拖拽调节", "en": "Click or drag to adjust"],
        "Live apply": ["zh": "改动即时写入手柄", "en": "Changes apply instantly"],
        "Scanning HID": ["zh": "正在扫描 HID 接口…", "en": "Scanning HID interfaces…"],
        "SAPJoy detected": ["zh": "已检测到手柄 · 等待配置连接", "en": "Controller detected · configuration offline"],
        "XInput mode notice": ["zh": "接收器在 XInput 模式 · 再按一次 M＋Home 切回配置模式",
                               "en": "Receiver in XInput mode · press M + Home again to switch back to config mode"],
        "SAPJoy input monitoring required": ["zh": "已检测到手柄 · 需要输入监控权限", "en": "Controller detected · Input Monitoring required"],
        "No pad": ["zh": "未连接手柄 · 改动只留在界面", "en": "No pad connected · changes stay in the UI"],
        "Connected short": ["zh": "已连接", "en": "Connected"],
        "Synced": ["zh": "C3 · 配置已同步", "en": "C3 · profile synced"],
        "Prev profile": ["zh": "上一档", "en": "Previous profile"],
        "Next profile": ["zh": "下一档", "en": "Next profile"],
        "Light": ["zh": "灯光", "en": "Lights"],
        "Write pad": ["zh": "写入手柄", "en": "Write to pad"],
        "Rescan": ["zh": "重新扫描", "en": "Rescan"],
        "Diagnostics": ["zh": "诊断", "en": "Diagnostics"],
        "Back to dashboard": ["zh": "回到总览", "en": "Back to dashboard"],
        "Home": ["zh": "回到总览", "en": "Dashboard"],
        "HID diagnostics": ["zh": "HID 诊断", "en": "HID Diagnostics"],
        "Clear channel cache": ["zh": "清除通道缓存", "en": "Clear channel cache"],
        "Close": ["zh": "关闭", "en": "Close"],
        "Hue": ["zh": "色相", "en": "Hue", "fr": "Teinte", "de": "Farbton", "es": "Tono",
                "it": "Tonalità", "ja": "色相", "ko": "색상", "pt": "Matiz", "pl": "Odcień",
                "ru": "Оттенок", "ar": "اللون"],
        "Curve Rate": ["zh": "曲率", "en": "Curve Rate", "fr": "Taux de courbe", "de": "Kurvenrate",
                       "es": "Tasa de curva", "it": "Tasso curva", "ja": "カーブ率", "ko": "곡선 비율",
                       "pt": "Taxa de curva", "pl": "Krzywizna", "ru": "Кривизна", "ar": "معدل المنحنى"],
        "Sensitivity": ["zh": "灵敏度", "en": "Sensitivity", "fr": "Sensibilité", "de": "Empfindlichkeit",
                        "es": "Sensibilidad", "it": "Sensibilità", "ja": "感度", "ko": "감도",
                        "pt": "Sensibilidade", "pl": "Czułość", "ru": "Чувствительность", "ar": "الحساسية"],
        "Linear": ["zh": "线性", "en": "Linear", "fr": "Linéaire", "de": "Linear", "es": "Lineal",
                   "it": "Lineare", "ja": "リニア", "ko": "선형", "pt": "Linear", "pl": "Liniowa",
                   "ru": "Линейная", "ar": "خطي"],
        "Concave": ["zh": "内凹", "en": "Concave", "fr": "Concave", "de": "Konkav", "es": "Cóncavo",
                    "it": "Concavo", "ja": "コンケーブ", "ko": "오목", "pt": "Côncavo", "pl": "Wklęsła",
                    "ru": "Вогнутая", "ar": "مقعر"],
        "Convex": ["zh": "凸起", "en": "Convex", "fr": "Convexe", "de": "Konvex", "es": "Convexo",
                   "it": "Convesso", "ja": "コンベックス", "ko": "볼록", "pt": "Convexo", "pl": "Wypukła",
                   "ru": "Выпуклая", "ar": "محدب"],
        "S-Curve": ["zh": "S 曲线", "en": "S-Curve", "fr": "Courbe S", "de": "S-Kurve", "es": "Curva S",
                    "it": "Curva S", "ja": "Sカーブ", "ko": "S커브", "pt": "Curva S", "pl": "Krzywa S",
                    "ru": "S-кривая", "ar": "منحنى S"],
        "Hair Trigger": ["zh": "快速扳机", "en": "Hair Trigger"],
        "Adaptive": ["zh": "自适应模式", "en": "Adaptive"],
        "Fixed": ["zh": "固定模式", "en": "Fixed"],
        "Off": ["zh": "关闭", "en": "Off", "fr": "Désactivé", "de": "Aus", "es": "Desactivado",
                "it": "Disattivato", "ja": "オフ", "ko": "끄기", "pt": "Desativado", "pl": "Wyłączone",
                "ru": "Выкл.", "ar": "إيقاف"],
        "Modified": ["zh": "已修改", "en": "Modified"],
        "Default short": ["zh": "默认", "en": "Default"],
        "No device": ["zh": "未找到会响应 BaseInfo 的设备", "en": "No device responded to BaseInfo"],
        "T4N Pro protocol pending": ["zh": "已发现 T4N Pro，但 SAPJoy 查询未获回包；请确认使用 USB 有线连接。", "en": "T4N Pro detected, but SAPJoy did not reply. Check the wired USB connection."],
        "T4N Pro connected": ["zh": "已识别 T4N Pro；按键映射已接入，机身写入仍待有线真机验证。", "en": "T4N Pro identified. Key mapping is implemented; wired device writes still need validation."],
        "SAPJoy onboard mapping": ["zh": "SAPJoy · 机内映射", "en": "SAPJoy · onboard mapping"],
        "Read config before writing": ["zh": "尚未确认配置读取成功，已阻止写入。", "en": "Configuration has not been read successfully; writing is blocked."],
        "Read interrupted": ["zh": "读取映射中断（连续无响应）", "en": "Mapping read interrupted (no response)"],
        "UI only": ["zh": "未连接手柄 · %@ 只改了界面", "en": "No pad connected · %@ changed in UI only"],
        "Write timeout": ["zh": "%@ 写入无响应", "en": "%@ write timed out"],
        "Written": ["zh": "已写入 %@", "en": "Wrote %@"],
        "Light toast": ["zh": "灯光", "en": "Lights"],
        "Vibration toast": ["zh": "震动强度", "en": "Vibration"],
        "Motion toast": ["zh": "体感", "en": "Motion"],
        "Rate toast": ["zh": "回报率", "en": "Report rate"],
        "Sleep toast": ["zh": "休眠设置", "en": "Sleep settings"],
        "Unsaved": ["zh": "%@ 的修改还没写入", "en": "%@ has unsaved changes"],
        "Demo key": ["zh": "演示模式：%@ 的改动没有写进硬件", "en": "Demo mode: %@ changes are not written to hardware"],
        "Wrote key": ["zh": "已写入 %@ → %@", "en": "Wrote %@ → %@"],
        "Restored": ["zh": "%@ 已恢复默认", "en": "%@ restored to default"],
        "Demo profile": ["zh": "演示模式：仅切换界面", "en": "Demo mode: UI only"],
        "Profile timeout": ["zh": "切档无响应", "en": "Profile switch timed out"],
        "Switched": ["zh": "已切到 %@", "en": "Switched to %@"],
        "Connected device": ["zh": "已连接 %@", "en": "Connected %@"],
        "Yaw": ["zh": "偏航", "en": "Yaw", "fr": "Lacet", "de": "Gieren", "es": "Guiñada",
                "it": "Imbardata", "ja": "ヨー", "ko": "요", "pt": "Guinada", "pl": "Odchylenie",
                "ru": "Рыскание", "ar": "انحراف"],
        "Roll": ["zh": "翻滚", "en": "Roll", "fr": "Roulis", "de": "Rollen", "es": "Alabeo",
                 "it": "Rollio", "ja": "ロール", "ko": "롤", "pt": "Rolagem", "pl": "Przechył",
                 "ru": "Крен", "ar": "دوران"],
        "Pitch": ["zh": "俯仰", "en": "Pitch", "fr": "Tangage", "de": "Nicken", "es": "Cabeceo",
                  "it": "Beccheggio", "ja": "ピッチ", "ko": "피치", "pt": "Arfagem", "pl": "Nachylenie",
                  "ru": "Тангаж", "ar": "ميل"],
        "Dynamic": ["zh": "动态", "en": "Dynamic"],
        "Precision": ["zh": "精准", "en": "Precision"],
    ]

    private init() {
        let saved = UserDefaults.standard.string(forKey: "GameSirPad.language") ?? "zh"
        code = Self.languages.contains(where: { $0.code == saved }) ? saved : "zh"
        load()
    }

    private func load() {
        let url = Bundle.main.url(forResource: "driver_l10n", withExtension: "json")
              ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                   .appendingPathComponent("Resources/driver_l10n.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else {
            return
        }
        dict = obj
    }

    /// 查驱动字典；先当前语言，再英文，最后 extras，都没有就返回 key 本身。
    func t(_ key: String) -> String {
        if let v = dict[code]?[key], !v.isEmpty { return v }
        if let v = dict["en"]?[key], !v.isEmpty { return v }
        if let v = extras[key]?[code], !v.isEmpty { return v }
        if let v = extras[key]?["en"], !v.isEmpty { return v }
        return key
    }

    func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }

    func set(_ code: String) {
        guard Self.languages.contains(where: { $0.code == code }) else { return }
        self.code = code
    }

    var current: Language {
        Self.languages.first { $0.code == code } ?? Self.languages[0]
    }
}

/// 便捷视图属性：所有面板都能 `L10n.t(...)` 直接拿文案，切换语言后随 ObservableObject 刷新。
extension View {
    func localized(_ key: String) -> String { L10n.shared.t(key) }
}
