/// The apps on Linux whose kind matters for asking first and for what is left out of pictures, by the
/// names of their desktop entries, their windows and their programs, in lower case.
enum KnownLinuxApps {
    /// Apps in which Return sends what is in the field.
    static let chats: Set = [
        "slack", "com.slack.slack", "slack_slack", "discord", "com.discordapp.discord", "com.discordapp.discordcanary", "discord_discord", "dev.vencord.vesktop",
        "vesktop", "org.telegram.desktop", "telegram-desktop", "telegramdesktop", "telegram-desktop_telegram-desktop", "io.github.tdesktop_x64.tdesktop",
        "app.drey.paperplane", "org.signal.signal", "signal-desktop", "signal-desktop_signal-desktop", "de.schmidhuberj.flare", "com.rtosta.zapzap",
        "io.github.mimbrero.whatsappdesktop", "whatsapp-for-linux", "com.github.eneshecan.whatsappforlinux", "com.ktechpit.whatsie", "whatsie",
        "com.github.ismaelmartinez.teams_for_linux", "teams-for-linux", "teams-for-linux_teams-for-linux", "im.riot.riot", "io.element.element", "element-desktop",
        "org.gnome.fractal", "io.github.nhekoreborn.nheko", "im.nheko.nheko", "nheko", "org.kde.neochat", "in.cinny.cinny", "im.dino.dino", "dino", "org.gajim.gajim",
        "org.gnome.polari", "io.github.hexchat", "hexchat", "org.kde.konversation", "im.pidgin.pidgin", "im.pidgin.pidgin3", "pidgin", "com.mattermost.desktop",
        "mattermost-desktop", "chat.rocket.rocketchat", "rocketchat-desktop", "org.zulip.zulip", "zulip", "com.wire.wiredesktop", "wire-desktop",
        "ch.threema.threema-web-desktop", "ch.threema.threema-desktop", "com.viber.viber", "viber", "sm.puri.chatty", "com.sindresorhus.caprine", "caprine",
        "org.ferdium.ferdium", "ferdium", "com.automattic.beeper.desktop", "beeper", "network.loki.session", "net.jami.jami",
    ]

    static let mails: Set = [
        "org.mozilla.thunderbird", "org.mozilla.thunderbird_esr", "net.thunderbird.thunderbird", "thunderbird", "thunderbird-bin", "thunderbird_thunderbird",
        "eu.betterbird.betterbird", "betterbird", "org.gnome.geary", "geary", "org.gnome.evolution", "evolution", "org.kde.kmail2", "org.kde.kmail", "kmail",
        "org.claws_mail.claws-mail", "claws-mail", "sylpheed", "com.getmailspring.mailspring", "mailspring", "mailspring_mailspring", "org.kde.trojita",
        "com.tutanota.tutanota", "tutanota-desktop", "me.proton.mail", "proton-mail", "org.desktop.balsa", "balsa", "net.blix.bluemail", "bluemail",
    ]

    static let fileManagers: Set = [
        "org.gnome.nautilus", "nautilus", "org.kde.dolphin", "dolphin", "nemo", "org.nemo", "caja", "caja-browser", "org.mate.caja", "thunar", "org.xfce.thunar",
        "pcmanfm", "pcmanfm-qt", "io.elementary.files", "org.kde.krusader", "krusader", "org.kde.index", "com.system76.cosmicfiles", "cosmic-files", "doublecmd",
        "spacefm", "org.kde.konqueror",
    ]

    /// Apps that keep passwords.
    static let keepers: Set = [
        "bitwarden", "bitwarden_bitwarden", "com.bitwarden.desktop", "keepassxc", "keepassxc_keepassxc", "org.keepassxc.keepassxc", "keepassx", "keepass2", "keepass",
        "1password", "1password_1password", "com.onepassword.onepassword", "org.gnome.world.secrets", "org.gnome.passwordsafe", "org.gnome.seahorse",
        "org.gnome.seahorse.application", "seahorse", "org.kde.kwalletmanager", "org.kde.kwalletmanager5", "kwalletmanager5", "kwalletmanager", "org.kde.keepsecret",
        "me.proton.pass", "proton-pass", "io.enpass.enpass", "enpass", "nordpass", "nordpass_nordpass", "com.nordpass.nordpass", "org.ijhack.qtpass", "qtpass",
        "keeperpasswordmanager", "keeper-password-manager", "com.dashlane.dashlane", "dashlane", "com.lastpass.lastpass", "com.belmoussaoui.authenticator",
        "org.gnome.authenticator", "com.yubico.yubioath", "com.yubico.authenticator", "dev.goldwarden.goldwarden", "com.quexten.goldwarden", "buttercup",
        "com.github.buttercup", "org.padloc.padloc", "padloc", "in.sinew.enpass", "com.siber.roboform", "gcr-prompter", "gcr-viewer", "org.kde.ksshaskpass",
        "org.kde.secretprompter",
    ]
}
