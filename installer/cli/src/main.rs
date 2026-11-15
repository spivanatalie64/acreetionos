use anyhow::{anyhow, Context, Result};
use clap::Parser;
use colored::Colorize;
use serde::Deserialize;
use std::fs;
use std::path::Path;
use std::process::Command;

#[derive(Parser, Debug)]
#[command(name = "acreetionos-installer", version, about = "Internet CLI installer for AcreetionOS — Rust edition")]
struct Cli {
    /// Target disk, e.g. /dev/sda (skips prompt)
    #[arg(long)]
    disk: Option<String>,
    /// Hostname for the installed system
    #[arg(long, default_value = "acreetionos")]
    hostname: String,
    /// Primary user to create
    #[arg(long, default_value = "natalie")]
    username: String,
    /// Password for root and the primary user
    #[arg(long, default_value = "acreetionos")]
    password: String,
    /// Locale
    #[arg(long, default_value = "en_US.UTF-8")]
    locale: String,
    /// Timezone (e.g. UTC, America/Chicago)
    #[arg(long, default_value = "UTC")]
    timezone: String,
    /// Non-interactive: accept defaults and chosen disk without prompting
    #[arg(long)]
    yes: bool,
    /// Print commands without executing them
    #[arg(long)]
    dry_run: bool,
    /// Subcommand
    #[command(subcommand)]
    command: Option<Commands>,
}

#[derive(clap::Subcommand, Debug)]
enum Commands {
    /// List detected block disks
    ListDisks,
    /// Run the installer (default)
    Install,
}

#[derive(Debug, Deserialize)]
struct LsblkDisk {
    name: String,
    size: Option<String>,
    #[serde(rename = "type")]
    dtype: Option<String>,
    model: Option<String>,
}

#[derive(Debug, Deserialize)]
struct LsblkOut {
    blockdevices: Vec<LsblkDisk>,
}

fn run(cmd: &str, args: &[&str], dry: bool) -> Result<()> {
    println!("{} {} {}", ">>".cyan(), cmd, args.join(" "));
    if dry {
        return Ok(());
    }
    let status = Command::new(cmd)
        .args(args)
        .status()
        .with_context(|| format!("failed to spawn {cmd}"))?;
    if !status.success() {
        return Err(anyhow!("command failed: {} {}", cmd, args.join(" ")));
    }
    Ok(())
}

fn run_output(cmd: &str, args: &[&str]) -> Result<String> {
    let out = Command::new(cmd)
        .args(args)
        .output()
        .with_context(|| format!("failed to spawn {cmd}"))?;
    if !out.status.success() {
        return Err(anyhow!(
            "{} {} failed: {}",
            cmd,
            args.join(" "),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout).to_string())
}

fn is_uefi() -> bool {
    Path::new("/sys/firmware/efi").exists()
}

fn list_disks() -> Result<Vec<(String, String, String)>> {
    let out = run_output("lsblk", &["-J", "-d", "-o", "NAME,SIZE,TYPE,MODEL"])?;
    let parsed: LsblkOut = serde_json::from_str(&out).context("parse lsblk json")?;
    let mut disks = Vec::new();
    for d in parsed.blockdevices {
        if d.dtype.as_deref() == Some("disk") {
            let model = d.model.clone().unwrap_or_default();
            let size = d.size.clone().unwrap_or_default();
            disks.push((format!("/dev/{}", d.name), size, model));
        }
    }
    Ok(disks)
}

fn print_disks(disks: &[(String, String, String)]) {
    println!("{}", "Available disks:".bold());
    for (i, (dev, size, model)) in disks.iter().enumerate() {
        println!("  [{i}] {dev}  {size}  {model}");
    }
}

fn choose_disk(cli_disk: Option<String>, yes: bool, dry: bool) -> Result<String> {
    let disks = list_disks()?;
    if disks.is_empty() {
        return Err(anyhow!("no disks detected"));
    }
    if let Some(d) = cli_disk {
        return Ok(d);
    }
    print_disks(&disks);
    if yes || dry {
        let chosen = disks[0].0.clone();
        println!("auto-selected {}", chosen);
        return Ok(chosen);
    }
    println!("Enter disk number to install to (DESTROYS ALL DATA):");
    let mut input = String::new();
    std::io::stdin().read_line(&mut input)?;
    let idx: usize = input.trim().parse().context("invalid selection")?;
    disks
        .get(idx)
        .map(|d| d.0.clone())
        .ok_or_else(|| anyhow!("out of range"))
}

fn partition(disk: &str, uefi: bool, dry: bool) -> Result<()> {
    if uefi {
        run("parted", &["-s", disk, "mklabel", "gpt"], dry)?;
        run(
            "parted",
            &["-s", disk, "mkpart", "ESP", "fat32", "1MiB", "513MiB"],
            dry,
        )?;
        run("parted", &["-s", disk, "set", "1", "esp", "on"], dry)?;
        run(
            "parted",
            &["-s", disk, "mkpart", "primary", "ext4", "513MiB", "100%"],
            dry,
        )?;
    } else {
        run("parted", &["-s", disk, "mklabel", "msdos"], dry)?;
        run(
            "parted",
            &["-s", disk, "mkpart", "primary", "ext4", "1MiB", "100%"],
            dry,
        )?;
        run("parted", &["-s", disk, "set", "1", "boot", "on"], dry)?;
    }
    let _ = run("partprobe", &[disk], dry);
    // udev settle; best-effort
    let _ = run("udevadm", &["settle"], dry);
    std::thread::sleep(std::time::Duration::from_secs(1));
    Ok(())
}

fn part_path(disk: &str, n: usize) -> String {
    if disk.chars().last().map(|c| c.is_ascii_digit()).unwrap_or(false) {
        format!("{disk}p{n}")
    } else {
        format!("{disk}{n}")
    }
}

fn format_parts(disk: &str, uefi: bool, dry: bool) -> Result<(String, Option<String>)> {
    let root = part_path(disk, if uefi { 2 } else { 1 });
    if uefi {
        let efi = part_path(disk, 1);
        run("mkfs.fat", &["-F32", &efi], dry)?;
        run("mkfs.ext4", &["-F", &root], dry)?;
        Ok((root, Some(efi)))
    } else {
        run("mkfs.ext4", &["-F", &root], dry)?;
        Ok((root, None))
    }
}

fn mount_all(root: &str, efi: &Option<String>, dry: bool) -> Result<()> {
    run("mkdir", &["-p", "/mnt"], dry)?;
    run("mount", &[root, "/mnt"], dry)?;
    if let Some(e) = efi {
        run("mkdir", &["-p", "/mnt/boot/efi"], dry)?;
        run("mount", &[e, "/mnt/boot/efi"], dry)?;
    } else {
        run("mkdir", &["-p", "/mnt/boot"], dry)?;
    }
    Ok(())
}

fn pacstrap(dry: bool) -> Result<()> {
    // Minimal AcreetionOS base set; extra packages pulled from repo via internet.
    // Pacman will resolve AcreetionOS repo over https://iso.acreetionos.org/...
    let pkgs = [
        "base",
        "linux",
        "linux-firmware",
        "grub",
        "efibootmgr",
        "networkmanager",
        "openssh",
        "sudo",
        "vim",
        "base-devel",
        "git",
    ];
    let mut args = vec!["/mnt"];
    args.extend(pkgs.iter().copied());
    run("pacstrap", &args, dry)?;
    Ok(())
}

fn gen_fstab(dry: bool) -> Result<()> {
    if dry {
        println!("{} genfstab -U /mnt >> /mnt/etc/fstab", ">>".cyan());
        return Ok(());
    }
    let out = run_output("genfstab", &["-U", "/mnt"])?;
    fs::create_dir_all("/mnt/etc").ok();
    fs::write("/mnt/etc/fstab", out)?;
    Ok(())
}

fn is_root() -> bool {
    // use libc if available via id command; fallback to /proc
    if let Ok(out) = Command::new("id").arg("-u").output() {
        return String::from_utf8_lossy(&out.stdout).trim() == "0";
    }
    fs::read_to_string("/proc/self/status")
        .ok()
        .and_then(|s| {
            s.lines()
                .find(|l| l.starts_with("Uid:"))
                .map(|l| l.to_string())
        })
        .map(|l| l.split_whitespace().nth(1).unwrap_or("1000") == "0")
        .unwrap_or(false)
}

fn arch_chroot(cmdstr: &str, dry: bool) -> Result<()> {
    println!("{} arch-chroot /mnt bash -c {}", ">>".cyan(), cmdstr);
    if dry {
        return Ok(());
    }
    let st = Command::new("arch-chroot")
        .args(["/mnt", "bash", "-c", cmdstr])
        .status()
        .context("spawn arch-chroot")?;
    if !st.success() {
        return Err(anyhow!("chroot command failed: {cmdstr}"));
    }
    Ok(())
}

fn configure(cli: &Cli, uefi: bool, disk: &str, dry: bool) -> Result<()> {
    arch_chroot(
        &format!("ln -sf /usr/share/zoneinfo/{} /etc/localtime", cli.timezone),
        dry,
    )?;
    arch_chroot("hwclock --systohc || true", dry)?;
    // locale: uncomment requested locale line then generate
    arch_chroot(
        &format!(
            "sed -i 's/^#{}[[:space:]]/{0} /' /etc/locale.gen || sed -i 's/^#en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen",
            cli.locale.replace('.', "\\.")
        ),
        dry,
    )?;
    arch_chroot("locale-gen", dry)?;
    arch_chroot(&format!("echo 'LANG={}' > /etc/locale.conf", cli.locale), dry)?;
    arch_chroot(&format!("echo {} > /etc/hostname", cli.hostname), dry)?;
    // hosts
    arch_chroot(
        &format!(
            "grep -q '{0}' /etc/hosts 2>/dev/null || echo '127.0.1.1 {0}' >> /etc/hosts",
            cli.hostname
        ),
        dry,
    )?;
    arch_chroot(&format!("echo 'root:{}' | chpasswd", cli.password), dry)?;
    arch_chroot(
        &format!(
            "id {} >/dev/null 2>&1 || useradd -m -G wheel {}",
            cli.username, cli.username
        ),
        dry,
    )?;
    arch_chroot(
        &format!("echo '{}:{}' | chpasswd", cli.username, cli.password),
        dry,
    )?;
    arch_chroot(
        "sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers",
        dry,
    )?;
    arch_chroot("systemctl enable sshd NetworkManager 2>/dev/null || true", dry)?;
    // also ensure sshd host keys exist
    arch_chroot("ssh-keygen -A 2>/dev/null || true", dry)?;
    if uefi {
        arch_chroot(
            "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=AcreetionOS",
            dry,
        )?;
    } else {
        arch_chroot(&format!("grub-install --target=i386-pc {disk}"), dry)?;
    }
    arch_chroot("grub-mkconfig -o /boot/grub/grub.cfg", dry)?;
    Ok(())
}

fn unmount_all(dry: bool) -> Result<()> {
    let _ = run("umount", &["-R", "/mnt"], dry);
    Ok(())
}

fn main() -> Result<()> {
    let cli = Cli::parse();

    if let Some(Commands::ListDisks) = cli.command {
        let disks = list_disks()?;
        print_disks(&disks);
        return Ok(());
    }
    if let Some(Commands::Install) = cli.command {
        // fall through to install
    }

    if !cli.dry_run && !is_root() {
        return Err(anyhow!("must run as root (try sudo)"));
    }

    let uefi = is_uefi();
    println!("{}", format!("UEFI mode: {uefi}").bold());

    let disk = choose_disk(cli.disk.clone(), cli.yes, cli.dry_run)?;
    println!("{}", format!("Selected disk: {disk}").red().bold());
    if !cli.yes && !cli.dry_run {
        println!("This will DESTROY all data on {disk}. Type 'yes' to continue:");
        let mut c = String::new();
        std::io::stdin().read_line(&mut c)?;
        if c.trim() != "yes" {
            return Err(anyhow!("aborted"));
        }
    }

    partition(&disk, uefi, cli.dry_run)?;
    let (root, efi) = format_parts(&disk, uefi, cli.dry_run)?;
    mount_all(&root, &efi, cli.dry_run)?;
    pacstrap(cli.dry_run)?;
    gen_fstab(cli.dry_run)?;
    configure(&cli, uefi, &disk, cli.dry_run)?;
    unmount_all(cli.dry_run)?;
    println!("{}", "Installation complete. Reboot now.".green().bold());
    Ok(())
}
