//! Milo-Setup.exe and Uninstall.exe: one small program.
//!
//! With files packed behind it (pack.sh) it installs them for this user, without administrator rights:
//! `%LOCALAPPDATA%\Programs\Milo`, a Start menu and a desktop shortcut, an entry in Installed apps.
//! Without, it is the uninstaller of the folder it is in. `--quiet` asks nothing and starts nothing.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
#[path = "keys.rs"]
#[allow(dead_code)]
mod keys;
#[path = "settings.rs"]
#[allow(dead_code)]
mod settings;
#[path = "unpack.rs"]
mod unpack;

fn main() {
    #[cfg(windows)]
    windows_setup::run();
}

#[cfg(windows)]
mod windows_setup {
    use std::path::{Path, PathBuf};
    use std::sync::Arc;
    use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
    use std::sync::mpsc::{Receiver, channel};
    use std::time::Duration;
    use std::{env, fs, thread};

    use windows::Win32::Foundation::{HWND, LPARAM, S_FALSE, S_OK, WPARAM};
    use windows::Win32::Globalization::GetUserDefaultLocaleName;
    use windows::Win32::System::Com::{CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, IPersistFile};
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Registry::{HKEY_CURRENT_USER, REG_DWORD, REG_SZ, REG_VALUE_TYPE, RegDeleteTreeW, RegSetKeyValueW};
    use windows::Win32::UI::Controls::*;
    use windows::Win32::UI::Shell::{IShellLinkW, ShellLink};
    use windows::Win32::UI::WindowsAndMessaging::{FindWindowW, IDCANCEL, IDOK, IDYES, PostMessageW, RegisterWindowMessageW, SendMessageW};
    use windows::core::{BOOL, HRESULT, HSTRING, Interface, PCWSTR, w};

    use crate::unpack::{Pack, unpack};
    use crate::{keys, settings};

    const ENTRY: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Uninstall\Milo");

    /// zh, en, ja, ko, es, fr, de, ru
    const WELCOME_TITLE: [&str; 8] = [
        "米洛 Milo — 纯开源、纯免费，安装前请确认",
        "Milo — 100% Open Source & Free (Read Before Installing)",
        "ミロ Milo — 完全オープンソース・無料（インストール前確認）",
        "밀로 Milo — 순수 오픈소스·무료 (설치 전 확인)",
        "Milo — 100 % código abierto y gratis (leer antes de instalar)",
        "Milo — 100 % open source et gratuit (à lire avant installation)",
        "Milo — 100 % Open Source & kostenlos (vor Installation lesen)",
        "Мило Milo — открытый код и бесплатно (прочтите перед установкой)",
    ];
    const WELCOME_BODY: [&str; 8] = [
        "【纯开源 · 纯免费 · 谨防非正版木马病毒】\n米洛纯开源、纯免费，具备看屏幕与操作电脑的能力。切勿下载安装任何非正版或第三方二次打包版本，极易遭遇木马病毒、恶意插件与窃密远控风险！\n官方下载只有两处：国内 https://modelscope.cn/models/xijie233333/milo，国外 https://github.com/xijie-su/milo/releases（安装前请核对 SHA-256 校验值）。\n\n【开源与商业许可协议】\n• 个人及年营收 100 万美元以下团队：纯开源、纯免费使用与修改。\n• 年营收超过 100 万美元的商业机构：须通过邮件协商取得书面商业授权（请在软件内「设置 › 关于 › 留言给开发者」或 GitHub 联系获取授权邮箱）。\n• 上游 Freefall 保留 MIT 许可；完整协议见安装目录 LICENSE 文件。",
        "[Open Source · Free · Anti-Malware Warning]\nMilo is 100% open source and free, and can see and control your screen. NEVER download unofficial or third-party repacked builds — they carry severe risks of trojans, viruses, and malicious plugins!\nOfficial releases ONLY: https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (verify SHA-256 before installing).\n\n[License Terms]\n• Individuals & entities up to USD $1,000,000 annual revenue: free and open source.\n• Commercial entities over USD $1,000,000 annual revenue: commercial license required via email negotiation (reach out via Settings > About > Write to the developer, or GitHub).\n• Upstream Freefall remains under MIT; full text in LICENSE.",
        "【完全オープンソース・無料・非公式版のマルウェアに注意】\nミロは完全オープンソース・無料で、画面を見て操作できます。トロイの木馬・ウイルス・不正プラグインの危険があるため、非公式版・改変版は絶対にインストールしないでください！\n公式配布元のみ：https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo（SHA-256 を確認）。\n\n【ライセンス条件】\n・個人および年商 100 万米ドル以下の団体：完全無料のオープンソース。\n・年商 100 万米ドルを超える法人：メール協議による商用ライセンスが必要（アプリ内「設定 › 情報 › 開発者にメッセージ」または GitHub から連絡）。\n・元の Freefall は MIT ライセンス（詳細は LICENSE を参照）。",
        "[순수 오픈소스 · 완전 무료 · 비공식 악성코드 주의]\n밀로는 화면을 보고 조작하는 완전 무료 오픈소스입니다. 트로이 목마, 바이러스, 악성 플러그인 위험이 매우 크므로 비공식·변조 버전을 절대 설치하지 마세요!\n공식 배포처만 이용: https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (설치 전 SHA-256 확인).\n\n[라이선스 안내]\n• 개인 및 연매출 100만 달러 이하 단체: 무료 오픈소스.\n• 연매출 100만 달러 초과 기업: 이메일 협의를 통한 상용 라이선스 필요(설정 › 정보 › 개발자에게 의견 보내기 또는 GitHub 문의).\n• 원본 Freefall은 MIT 라이선스를 유지하며 전문은 LICENSE 파일에 있습니다.",
        "[Código abierto · Gratis · Aviso contra malware]\nMilo es 100 % código abierto y gratis, y puede ver y controlar tu pantalla. NUNCA instales copias no oficiales: conllevan grave riesgo de troyanos, virus y plugins maliciosos.\nSolo lanzamientos oficiales: https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (verifica el SHA-256).\n\n[Licencia]\n• Uso personal y entidades hasta 1.000.000 USD de ingresos anuales: gratis y código abierto.\n• Empresas con ingresos superiores a 1.000.000 USD: se requiere licencia comercial por correo (Ajustes › Acerca de › Escribir al desarrollador o GitHub).\n• Freefall base conserva licencia MIT; texto completo en LICENSE.",
        "[Open source · Gratuit · Alerte anti-malware]\nMilo est 100 % open source et gratuit, avec accès à l'écran et aux clics. N'installez JAMAIS de copies non officielles : risque élevé de chevaux de Troie, virus et plugins malveillants !\nSource officielle unique : https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (vérifiez le SHA-256).\n\n[Licence]\n• Particuliers et entités jusqu'à 1 000 000 USD de CA annuel : gratuit et open source.\n• Entreprises dépassant 1 000 000 USD de CA annuel : licence commerciale par e-mail requise (Réglages › À propos › Écrire au développeur ou GitHub).\n• Freefall d'origine reste sous licence MIT ; texte complet dans LICENSE.",
        "[Open Source · Kostenlos · Schutz vor Schadsoftware]\nMilo ist 100 % quelloffen und kostenlos und kann Bildschirm und Maus steuern. Installiere NIEMALS inoffizielle Kopien – hohes Risiko von Trojanern, Viren und schädlichen Plugins!\nEinzige offizielle Quelle: https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (SHA-256 prüfen).\n\n[Lizenzbedingungen]\n• Privatpersonen & Organisationen bis 1.000.000 USD Jahresumsatz: kostenlos & Open Source.\n• Unternehmen über 1.000.000 USD Jahresumsatz: kommerzielle Lizenz per E-Mail nötig (Einstellungen › Über › An den Entwickler schreiben oder GitHub).\n• Original-Freefall bleibt MIT; vollständiger Text in LICENSE.",
        "[Открытый код · Бесплатно · Защита от вирусов]\nМило полностью бесплатен и с открытым кодом, но видит экран и управляет вводом. НИКОГДА не ставьте неофициальные сборки — велик риск троянов, вирусов и вредоносных плагинов!\nЕдинственный официальный источник: https://github.com/xijie-su/milo/releases / https://modelscope.cn/models/xijie233333/milo (проверьте SHA-256).\n\n[Лицензия]\n• Частные лица и организации с выручкой до 1 000 000 USD в год: бесплатно и с открытым кодом.\n• Компании с выручкой свыше 1 000 000 USD в год: требуется коммерческая лицензия по почте (Настройки › О приложении › Написать разработчику или GitHub).\n• Исходный Freefall сохраняет лицензию MIT; полный текст в LICENSE.",
    ];
    const WELCOME_AGREE: [&str; 8] = [
        "我已确认安装包来自官方正版渠道，并同意上述开源与商业许可协议",
        "I confirm this installer is from the official source and agree to the license terms",
        "公式配布元から入手したことを確認し、上記ライセンスに同意します",
        "공식 경로로 받은 설치 파일임을 확인하며 위 라이선스에 동의합니다",
        "Confirmo que proviene del canal oficial y acepto la licencia",
        "Je confirme la source officielle et j'accepte les conditions de licence",
        "Ich bestätige die offizielle Quelle und akzeptiere die Lizenzbedingungen",
        "Подтверждаю официальный источник и принимаю условия лицензии",
    ];
    const INSTALLING: [&str; 8] = ["正在安装米洛…", "Installing Milo…", "ミロをインストール中…", "밀로 설치 중…", "Instalando Milo…", "Installation de Milo…", "Milo wird installiert …", "Устанавливается Мило…"];
    const NOT_INSTALLED: [&str; 8] = ["米洛没装成", "Milo was not installed", "ミロをインストールできませんでした", "밀로를 설치하지 못했습니다", "No se pudo instalar Milo", "Milo n’a pas été installé", "Milo wurde nicht installiert", "Не удалось установить Мило"];
    const CUT: [&str; 8] = ["安装包不完整，请重新下载。", "This file is incomplete. Please download it again.", "ファイルが不完全です。もう一度ダウンロードしてください。", "파일이 불완전합니다. 다시 내려받으세요.", "El archivo está incompleto. Descárgalo de nuevo.", "Le fichier est incomplet. Téléchargez-le à nouveau.", "Die Datei ist unvollständig. Bitte erneut herunterladen.", "Файл неполный. Скачайте его ещё раз."];
    const REMOVE: [&str; 8] = ["卸载米洛？", "Uninstall Milo?", "ミロをアンインストールしますか？", "밀로를 제거할까요?", "¿Desinstalar Milo?", "Désinstaller Milo ?", "Milo deinstallieren?", "Удалить Мило?"];
    const ALSO: [&str; 8] = ["设置、密钥、记录和下载的听写模型也一起删掉", "Also delete settings, keys, records and downloaded speech models", "設定・キー・記録・音声認識モデルも削除する", "설정, 키, 기록, 내려받은 음성 인식 모델도 삭제", "Borrar también ajustes, claves, registros y modelos de voz", "Supprimer aussi les réglages, clés, historiques et modèles vocaux", "Auch Einstellungen, Schlüssel, Aufzeichnungen und Sprachmodelle löschen", "Удалить также настройки, ключи, записи и речевые модели"];
    const REMOVING: [&str; 8] = ["正在卸载米洛…", "Uninstalling Milo…", "ミロをアンインストール中…", "밀로 제거 중…", "Desinstalando Milo…", "Désinstallation de Milo…", "Milo wird deinstalliert …", "Удаляется Мило…"];
    const REMOVED: [&str; 8] = ["米洛已经卸载。", "Milo is uninstalled.", "ミロをアンインストールしました。", "밀로를 제거했습니다.", "Milo se ha desinstalado.", "Milo est désinstallé.", "Milo ist deinstalliert.", "Мило удалён."];

    fn say(words: [&str; 8]) -> HSTRING {
        let mut name = [0u16; 85];
        // SAFETY: the buffer has the length the call asks for.
        let n = unsafe { GetUserDefaultLocaleName(&mut name) }.max(1) as usize - 1;
        let tag = String::from_utf16_lossy(&name[..n]).to_lowercase();
        let at = ["zh", "en", "ja", "ko", "es", "fr", "de", "ru"].iter().position(|l| tag.starts_with(l)).unwrap_or(1);
        HSTRING::from(words[at])
    }

    fn home() -> PathBuf {
        env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(env::temp_dir).join(r"Programs\Milo")
    }

    fn shortcuts() -> Vec<PathBuf> {
        // The desktop may live in OneDrive: Windows knows where.
        let desktop = {
            use windows::Win32::UI::Shell::{FOLDERID_Desktop, KF_FLAG_DEFAULT, SHGetKnownFolderPath};
            // SAFETY: the string is copied; its few bytes are never freed, the program ends soon.
            unsafe { SHGetKnownFolderPath(&FOLDERID_Desktop, KF_FLAG_DEFAULT, None).ok().and_then(|p| p.to_string().ok()) }
        };
        let start = env::var_os("APPDATA").map(|a| PathBuf::from(a).join(r"Microsoft\Windows\Start Menu\Programs"));
        [desktop.map(PathBuf::from), start].into_iter().flatten().map(|d| d.join("米洛 Milo.lnk")).collect()
    }

    pub fn run() {
        // SAFETY: once, at the start of the thread that uses the shell link.
        unsafe {
            let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        }
        let quiet = env::args().any(|a| a == "--quiet");
        let me = env::current_exe().unwrap_or_default();
        let code = match Pack::open(&me) {
            Ok(Some(pack)) => install(pack, quiet),
            Ok(None) if me.parent().is_some_and(|d| d.join("Milo.exe").exists()) => uninstall(&me, quiet),
            _ => {
                tell(&say(NOT_INSTALLED), &say(CUT), quiet);
                1
            }
        };
        std::process::exit(code)
    }

    fn confirm_install() -> bool {
        let (title, body, agree) = (say(WELCOME_TITLE), say(WELCOME_BODY), say(WELCOME_AGREE));
        let c = TASKDIALOGCONFIG {
            dwFlags: TDF_ALLOW_DIALOG_CANCELLATION | TDF_SIZE_TO_CONTENT,
            dwCommonButtons: TDCBF_OK_BUTTON | TDCBF_CANCEL_BUTTON,
            pszMainInstruction: PCWSTR(title.as_ptr()),
            pszContent: PCWSTR(body.as_ptr()),
            pszVerificationText: PCWSTR(agree.as_ptr()),
            pfCallback: Some(gate_tick),
            ..dialog()
        };
        let (mut pressed, mut ticked) = (0, BOOL(0));
        // SAFETY: strings outlive the modal dialog.
        unsafe {
            let _ = TaskDialogIndirect(&c, Some(&mut pressed), None, Some(&mut ticked));
        }
        pressed == IDOK.0 && ticked.as_bool()
    }

    unsafe extern "system" fn gate_tick(h: HWND, what: TASKDIALOG_NOTIFICATIONS, w: WPARAM, _: LPARAM, _: isize) -> HRESULT {
        let enable = |on: usize| {
            // SAFETY: the dialog's own window.
            unsafe { SendMessageW(h, TDM_ENABLE_BUTTON.0 as u32, Some(WPARAM(IDOK.0 as usize)), Some(LPARAM(on as isize))) };
        };
        match what {
            TDN_CREATED => enable(0),
            TDN_VERIFICATION_CLICKED => enable(if w.0 != 0 { 1 } else { 0 }),
            _ => {}
        }
        S_OK
    }

    fn install(pack: Pack, quiet: bool) -> i32 {
        if !quiet && !confirm_install() {
            return 2;
        }
        let (done, total) = (Arc::new(AtomicU64::new(0)), pack.size.max(1));
        let (send, result) = channel();
        let count = done.clone();
        thread::spawn(move || {
            let _ = send.send(put(pack, &count));
        });
        let result = if quiet { result.recv().unwrap_or_else(|e| Err(e.to_string())) } else { watch(&say(INSTALLING), result, &done, total) };
        if let Err(e) = result {
            tell(&say(NOT_INSTALLED), &HSTRING::from(e), quiet);
            return 1;
        }
        if !quiet {
            let _ = std::process::Command::new(home().join("Milo.exe")).current_dir(home()).spawn();
        }
        0
    }

    /// Unpacks next to the installed one and swaps the two folders: an update that fails half way leaves the old Milo.
    fn put(pack: Pack, done: &AtomicU64) -> Result<(), String> {
        let home = home();
        let (new, old) = (home.with_extension("new"), home.with_extension("old"));
        let text = |e: std::io::Error| e.to_string();
        let _ = fs::remove_dir_all(&new);
        let version = pack.version.clone();
        let size = pack.size;
        unpack(pack, &new, |n| done.store(n, Relaxed)).map_err(|e| {
            let _ = fs::remove_dir_all(&new);
            e
        })?;
        close_running();
        let _ = fs::remove_dir_all(&old);
        if home.exists() {
            again(|| fs::rename(&home, &old)).map_err(text)?;
        }
        if let Err(e) = again(|| fs::rename(&new, &home)) {
            let _ = fs::rename(&old, &home);
            return Err(text(e));
        }
        let _ = fs::remove_dir_all(&old);
        for link in shortcuts() {
            shortcut(&link, &home.join("Milo.exe")).map_err(|e| e.message())?;
        }
        let quoted = |p: PathBuf| format!("\"{}\"", p.display());
        let uninstall = quoted(home.join("Uninstall.exe"));
        for (name, value) in [
            (w!("DisplayName"), "米洛 Milo".to_string()),
            (w!("DisplayVersion"), version),
            (w!("Publisher"), "xijie-su".into()),
            (w!("URLInfoAbout"), "https://github.com/xijie-su/milo".into()),
            (w!("DisplayIcon"), home.join("Milo.exe").display().to_string()),
            (w!("InstallLocation"), home.display().to_string()),
            (w!("QuietUninstallString"), format!("{uninstall} --quiet")),
            (w!("UninstallString"), uninstall),
        ] {
            let wide: Vec<u8> = value.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect();
            entry(name, REG_SZ, &wide);
        }
        for (name, n) in [(w!("NoModify"), 1), (w!("NoRepair"), 1), (w!("EstimatedSize"), (size / 1024) as u32)] {
            entry(name, REG_DWORD, &n.to_le_bytes());
        }
        Ok(())
    }

    fn entry(name: PCWSTR, kind: REG_VALUE_TYPE, data: &[u8]) {
        // SAFETY: the data has the length given. A missing entry only hides Milo from Installed apps.
        unsafe {
            let _ = RegSetKeyValueW(HKEY_CURRENT_USER, ENTRY, name, kind.0, Some(data.as_ptr().cast()), data.len() as u32);
        }
    }

    /// A virus scanner may hold a new file for a moment.
    fn again(mut f: impl FnMut() -> std::io::Result<()>) -> std::io::Result<()> {
        for _ in 0..20 {
            if f().is_ok() {
                return Ok(());
            }
            thread::sleep(Duration::from_millis(400));
        }
        f()
    }

    fn shortcut(at: &Path, program: &Path) -> windows::core::Result<()> {
        // SAFETY: plain calls with strings that outlive them.
        unsafe {
            // put() runs on its own thread.
            let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
            let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
            link.SetPath(&HSTRING::from(program))?;
            link.SetWorkingDirectory(&HSTRING::from(program.parent().unwrap_or(program)))?;
            link.cast::<IPersistFile>()?.Save(&HSTRING::from(at), true)
        }
    }

    /// Asks a running Milo to end, and waits for it.
    fn close_running() {
        // SAFETY: plain calls; the window may be gone at any time, then they fail.
        unsafe {
            let quit = RegisterWindowMessageW(w!("MiloQuit"));
            for n in 0..40 {
                let Ok(h) = FindWindowW(w!("MiloChat"), None) else { break };
                // Again every two seconds: a Milo that is just starting may miss it.
                if n % 8 == 0 {
                    let _ = PostMessageW(Some(h), quit, WPARAM(0), LPARAM(0));
                }
                thread::sleep(Duration::from_millis(250));
            }
        }
    }

    fn uninstall(me: &Path, quiet: bool) -> i32 {
        let mut all = false;
        if !quiet {
            let (title, also) = (say(REMOVE), say(ALSO));
            let c = TASKDIALOGCONFIG {
                dwCommonButtons: TDCBF_YES_BUTTON | TDCBF_NO_BUTTON,
                pszMainInstruction: PCWSTR(title.as_ptr()),
                pszVerificationText: PCWSTR(also.as_ptr()),
                ..dialog()
            };
            let (mut pressed, mut ticked) = (0, BOOL(0));
            // SAFETY: the strings outlive the dialog.
            unsafe {
                let _ = TaskDialogIndirect(&c, Some(&mut pressed), None, Some(&mut ticked));
            }
            if pressed != IDYES.0 {
                return 2;
            }
            all = ticked.as_bool();
        }
        let (send, result) = channel();
        let me = me.to_path_buf();
        thread::spawn(move || {
            let _ = send.send(remove(&me, all).map_err(|e| e.to_string()));
        });
        let gone = if quiet { result.recv().unwrap_or_else(|e| Err(e.to_string())) } else { watch(&say(REMOVING), result, &Arc::default(), 0) };
        match gone {
            Ok(()) => tell(&say(REMOVED), &HSTRING::new(), quiet),
            Err(e) => tell(&HSTRING::from(home().as_path()), &HSTRING::from(e), quiet),
        }
        0
    }

    fn remove(me: &Path, all: bool) -> std::io::Result<()> {
        close_running();
        // A running program can be moved, not deleted: this one waits in the temporary folder.
        let _ = fs::rename(me, env::temp_dir().join(format!("milo-uninstall-{}.exe", std::process::id())));
        let home = me.parent().unwrap_or(me).to_path_buf();
        let gone = again(|| fs::remove_dir_all(&home));
        for link in shortcuts() {
            let _ = fs::remove_file(link);
        }
        // SAFETY: Milo's own entry.
        unsafe {
            let _ = RegDeleteTreeW(HKEY_CURRENT_USER, ENTRY);
        }
        if all {
            forget();
        }
        gone
    }

    /// Everything Milo kept on this computer.
    fn forget() {
        for p in &settings::PROVIDERS {
            let _ = keys::set(p.key, "");
        }
        let _ = fs::remove_dir_all(settings::folder("APPDATA"));
        let _ = fs::remove_dir_all(settings::folder("LOCALAPPDATA"));
        // The brain's folder is shared with Freefall itself, when that is installed too.
        let freefall = env::var_os("LOCALAPPDATA").map(PathBuf::from).is_some_and(|d| d.join(r"Programs\Freefall").exists());
        if let (false, Some(home)) = (freefall, env::var_os("USERPROFILE")) {
            let _ = fs::remove_dir_all(PathBuf::from(home).join(".freefall"));
        }
    }

    fn dialog() -> TASKDIALOGCONFIG {
        // SAFETY: the program itself; icon 1 is in build.rs.
        let me = unsafe { GetModuleHandleW(None) }.unwrap_or_default();
        TASKDIALOGCONFIG {
            cbSize: size_of::<TASKDIALOGCONFIG>() as u32,
            hInstance: me.into(),
            pszWindowTitle: w!("米洛 Milo"),
            Anonymous1: TASKDIALOGCONFIG_0 { pszMainIcon: PCWSTR(1 as _) },
            dwFlags: TDF_ALLOW_DIALOG_CANCELLATION,
            ..Default::default()
        }
    }

    fn tell(title: &HSTRING, text: &HSTRING, quiet: bool) {
        if quiet {
            return;
        }
        let c = TASKDIALOGCONFIG {
            dwCommonButtons: TDCBF_OK_BUTTON,
            pszMainInstruction: PCWSTR(title.as_ptr()),
            pszContent: PCWSTR(text.as_ptr()),
            ..dialog()
        };
        // SAFETY: the strings outlive the dialog.
        unsafe {
            let _ = TaskDialogIndirect(&c, None, None, None);
        }
    }

    struct Watch {
        result: Receiver<Result<(), String>>,
        done: Arc<AtomicU64>,
        total: u64,
        end: Option<Result<(), String>>,
    }

    /// The progress dialog; with no `total`, the bar just keeps moving. It closes by itself; it has no way to stop
    /// half way.
    fn watch(title: &HSTRING, result: Receiver<Result<(), String>>, done: &Arc<AtomicU64>, total: u64) -> Result<(), String> {
        let mut w = Watch { result, done: done.clone(), total, end: None };
        let bar = if total == 0 { TDF_SHOW_MARQUEE_PROGRESS_BAR } else { TDF_SHOW_PROGRESS_BAR };
        let c = TASKDIALOGCONFIG {
            dwFlags: bar | TDF_CALLBACK_TIMER,
            dwCommonButtons: TDCBF_CANCEL_BUTTON,
            pszMainInstruction: PCWSTR(title.as_ptr()),
            pfCallback: Some(tick),
            lpCallbackData: &mut w as *mut Watch as isize,
            ..dialog()
        };
        // SAFETY: `w` and the strings outlive the dialog, which calls back on this thread only.
        unsafe {
            let _ = TaskDialogIndirect(&c, None, None, None);
        }
        w.end.unwrap_or_else(|| w.result.recv().unwrap_or_else(|e| Err(e.to_string())))
    }

    unsafe extern "system" fn tick(h: HWND, what: TASKDIALOG_NOTIFICATIONS, _: WPARAM, _: LPARAM, data: isize) -> HRESULT {
        // SAFETY: the pointer `watch` gave, on the same thread.
        let w = unsafe { &mut *(data as *mut Watch) };
        let send = |m: TASKDIALOG_MESSAGES, a: usize, b: isize| {
            // SAFETY: the dialog's own window.
            unsafe { SendMessageW(h, m.0 as u32, Some(WPARAM(a)), Some(LPARAM(b))) };
        };
        let cancel = IDCANCEL.0 as usize;
        match what {
            TDN_CREATED => {
                send(TDM_ENABLE_BUTTON, cancel, 0);
                if w.total == 0 {
                    send(TDM_SET_PROGRESS_BAR_MARQUEE, 1, 0);
                }
            }
            TDN_TIMER => {
                if let Some(part) = (w.done.load(Relaxed) * 100).checked_div(w.total) {
                    send(TDM_SET_PROGRESS_BAR_POS, part as usize, 0);
                }
                if let Ok(r) = w.result.try_recv() {
                    w.end = Some(r);
                    send(TDM_ENABLE_BUTTON, cancel, 1);
                    send(TDM_CLICK_BUTTON, cancel, 0);
                }
            }
            TDN_BUTTON_CLICKED if w.end.is_none() => return S_FALSE,
            _ => {}
        }
        S_OK
    }
}
