//! Which app, folder or address `open "Name"` means. Pure, tested on any OS; `open.rs` does the opening.

/// A web address or a mail draft.
pub fn link(name: &str) -> Option<&str> {
    let n = name.trim();
    let low = n.to_ascii_lowercase();
    (["https://", "http://", "mailto:"].iter().any(|s| low.starts_with(s)) && !n.contains(char::is_whitespace)).then_some(n)
}

/// The user's folder: its name under the profile folder ("" is the profile itself).
pub fn folder(name: &str) -> Option<&'static str> {
    const FOLDERS: [(&str, &[&str]); 7] = [
        ("Downloads", &["downloads", "下载", "下載", "ダウンロード", "다운로드", "descargas", "téléchargements", "загрузки"]),
        ("Documents", &["documents", "文档", "文件", "ドキュメント", "문서", "documentos", "dokumente", "документы"]),
        ("Desktop", &["desktop", "桌面", "デスクトップ", "바탕 화면", "바탕화면", "escritorio", "bureau", "рабочий стол"]),
        ("Pictures", &["pictures", "图片", "圖片", "ピクチャ", "사진", "imágenes", "images", "bilder", "изображения"]),
        ("Music", &["music", "音乐", "音樂", "ミュージック", "음악", "música", "musique", "musik", "музыка"]),
        ("Videos", &["videos", "视频", "影片", "ビデオ", "동영상", "vídeos", "vidéos", "видео"]),
        ("", &["home", "主文件夹", "ホーム", "홈", "inicio", "accueil"]),
    ];
    let n = plain(name);
    FOLDERS.iter().find(|(_, names)| names.contains(&n.as_str())).map(|(f, _)| *f)
}

/// Apps of Windows whose name changes with its language: words for it, and a part of its id.
const BUILT_IN: [(&[&str], &str); 16] = [
    (&["calculator", "calc", "计算器", "計算機", "電卓", "계산기", "calculadora", "calculatrice", "rechner", "калькулятор"], "windowscalculator"),
    (&["notepad", "记事本", "記事本", "メモ帳", "메모장", "bloc de notas", "bloc-notes", "editor", "блокнот"], "notepad"),
    (&["settings", "设置", "設定", "설정", "configuración", "paramètres", "einstellungen", "параметры"], "immersivecontrolpanel"),
    (&["file explorer", "explorer", "finder", "文件资源管理器", "资源管理器", "檔案總管", "エクスプローラー", "파일 탐색기", "explorador de archivos", "explorateur de fichiers", "explorer", "проводник"], "microsoft.windows.explorer"),
    (&["paint", "画图", "小畫家", "ペイント", "그림판"], "paint"),
    (&["photos", "照片", "相片", "フォト", "fotos", "фотографии"], ".photos"),
    (&["clock", "alarms & clock", "时钟", "時鐘", "クロック", "시계", "reloj", "horloge", "uhr", "часы"], "windowsalarms"),
    (&["camera", "相机", "相機", "カメラ", "카메라", "cámara", "caméra", "kamera", "камера"], "windowscamera"),
    (&["microsoft store", "store", "微软商店", "app store"], "windowsstore"),
    (&["terminal", "windows terminal", "终端", "終端機", "ターミナル", "터미널", "терминал"], "windowsterminal"),
    (&["browser", "web browser", "safari", "浏览器", "瀏覽器", "ブラウザ", "브라우저", "navegador", "navigateur", "браузер", "edge"], "msedge"),
    (&["command prompt", "cmd", "命令提示符"], "\\cmd.exe"),
    (&["registry editor", "注册表编辑器"], "\\regedit.exe"),
    (&["snipping tool", "截图工具", "截图"], "screensketch"),
    (&["media player", "windows media player", "媒体播放器"], "zunemusic"),
    (&["mail", "outlook", "邮件", "郵件", "メール", "메일", "correo", "courrier", "почта"], "outlook"),
];

/// Lower case, without the ".exe", quotes and doubled spaces.
pub fn plain(name: &str) -> String {
    let n = name.trim().trim_matches(['"', '“', '”', '「', '」']).to_lowercase();
    let n = n.strip_suffix(".exe").unwrap_or(&n);
    n.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Is the window of the program at `path`, titled `title`, one of the app `asked` for? By the program's
/// name, by the end of the title ("… - Google Chrome"), or as the same app of Windows in another language.
pub fn same(asked: &str, path: &str, title: &str) -> bool {
    let q = plain(asked);
    let title = plain(title.rsplit(" - ").next().unwrap_or_default());
    let parts: Vec<String> = path.split('\\').map(plain).collect();
    if q.is_empty() {
        return false;
    }
    if parts.last() == Some(&q) || title == q {
        return true;
    }
    BUILT_IN.iter().filter(|(names, _)| names.contains(&q.as_str())).any(|(names, id)| {
        names.contains(&title.as_str()) || parts.iter().any(|p| p == id || (p.starts_with("microsoft.") && p.contains(id)))
    })
}

/// The id of a Windows app is English in every language: "Sound Recorder" is in Microsoft.WindowsSoundRecorder_8we….
fn in_id(q: &str, id: &str) -> bool {
    let q: String = q.split(' ').filter(|w| !["microsoft", "windows", "app"].contains(w)).collect();
    q.len() >= 4 && id.split_once('_').is_some_and(|(app, _)| app.contains(&q))
}

/// The best of `apps` (shown name, id) for the asked name.
pub fn best<'a>(asked: &str, apps: &'a [(String, String)]) -> Option<&'a (String, String)> {
    let q = plain(asked);
    if q.is_empty() {
        return None;
    }
    let ids: Vec<&str> = BUILT_IN.iter().filter(|(names, _)| names.contains(&q.as_str())).map(|(_, id)| *id).collect();
    let score = |(name, id): &(String, String)| -> Option<u32> {
        let (n, id) = (plain(name), id.to_lowercase());
        // 卸载、说明这类入口不是要开的程序
        let side = ["uninstall", "卸载", "readme", "help", "帮助", "website"].iter().any(|w| n.contains(w) && !q.contains(w));
        if side {
            return None;
        }
        let word = |w: &str| n.split(|c: char| !c.is_alphanumeric()).any(|p| p == w);
        let rank = if n == q {
            0
        } else if ids.iter().any(|i| id.contains(i)) {
            1
        } else if n.starts_with(&q) {
            2
        } else if q.split(' ').all(word) {
            3
        } else if q.chars().count() >= 2 && n.contains(&q) {
            4
        } else if n.chars().count() >= 3 && q.contains(&n) {
            5
        } else if in_id(&q, &id) {
            6
        } else {
            return None;
        };
        Some(rank * 1000 + n.chars().count().min(999) as u32)
    };
    apps.iter().filter_map(|a| score(a).map(|s| (s, a))).min_by_key(|(s, _)| *s).map(|(_, a)| a)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn apps() -> Vec<(String, String)> {
        [
            ("计算器", "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"),
            ("记事本", "Microsoft.WindowsNotepad_8wekyb3d8bbwe!App"),
            ("Notepad++", "C:\\Program Files\\Notepad++\\notepad++.exe"),
            ("Google Chrome", "Chrome"),
            ("Uninstall Chrome Helper", "x"),
            ("Microsoft Edge", "MSEdge"),
            ("Visual Studio Code", "Microsoft.VisualStudioCode"),
            ("微信", "Tencent.WeChat"),
            ("Word", "Microsoft.Office.WINWORD.EXE.15"),
            ("WordPad", "w"),
            ("录音机", "Microsoft.WindowsSoundRecorder_8wekyb3d8bbwe!App"),
            ("便笺", "Microsoft.MicrosoftStickyNotes_8wekyb3d8bbwe!App"),
            ("命令提示符", "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\\cmd.exe"),
            ("照片", "Microsoft.OneDrive.Photos_8wekyb3d8bbwe!OneDrive.App"),
        ]
        .map(|(a, b)| (a.to_string(), b.to_string()))
        .to_vec()
    }

    #[test]
    fn it_finds_the_app_the_model_means() {
        let a = apps();
        for (asked, name) in [
            ("Calculator", "计算器"),
            ("Notepad", "记事本"),
            ("notepad++", "Notepad++"),
            ("Chrome", "Google Chrome"),
            ("google chrome", "Google Chrome"),
            ("Code", "Visual Studio Code"),
            ("微信", "微信"),
            ("Word", "Word"),
            ("Microsoft Word", "Word"),
            ("浏览器", "Microsoft Edge"),
            ("Edge", "Microsoft Edge"),
            ("“WeChat”", ""),
            ("Sound Recorder", "录音机"),
            ("Microsoft Sticky Notes", "便笺"),
            ("Command Prompt", "命令提示符"),
            ("Photos", "照片"),
            ("Windows", ""),
            ("Photoshop", ""),
        ] {
            assert_eq!(best(asked, &a).map(|x| x.0.as_str()).unwrap_or_default(), name, "{asked}");
        }
    }

    #[test]
    fn it_knows_a_window_that_is_already_there() {
        let store = "C:\\Program Files\\WindowsApps\\Microsoft.WindowsCalculator_11.2_x64__8wekyb3d8bbwe\\CalculatorApp.exe";
        assert!(same("Calculator", store, "计算器"));
        assert!(same("Notepad", "C:\\Windows\\System32\\notepad.exe", "无标题 - 记事本"));
        assert!(same("Settings", "C:\\Windows\\ImmersiveControlPanel\\SystemSettings.exe", "设置"));
        assert!(same("Edge", "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe", "新建标签页"));
        assert!(same("File Explorer", "C:\\Windows\\explorer.exe", "下载 - 文件资源管理器"));
        assert!(same("Google Chrome", "C:\\x\\chrome.exe", "News - Google Chrome"));
        assert!(!same("Notepad", "C:\\Program Files\\Notepad++\\notepad++.exe", "a.txt - Notepad++"));
        assert!(!same("File Explorer", "C:\\Windows\\explorer.exe", "Program Manager"));
        assert!(!same("Calculator", "C:\\x\\chrome.exe", "Tax - Google Chrome"));
    }

    #[test]
    fn links_and_folders_are_told_apart_from_apps() {
        assert_eq!(link(" https://example.com/a?b=c "), Some("https://example.com/a?b=c"));
        assert_eq!(link("mailto:user@example.com"), Some("mailto:user@example.com"));
        for bad in ["file:///C:/x", "javascript:alert(1)", "ms-settings:", "https://a b", "C:\\Windows\\cmd.exe"] {
            assert_eq!(link(bad), None, "{bad}");
        }
        assert_eq!(folder("下载"), Some("Downloads"));
        assert_eq!(folder("Desktop"), Some("Desktop"));
        assert_eq!(folder("Chrome"), None);
    }
}
