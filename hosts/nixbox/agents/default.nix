# The agent roster — every hermes-agent MicroVM on this host.
#
# Each agent gets its own /24 (192.168.<octet>.0/24), MAC, bridge and state
# dirs, all derived from `name` by mkAgent. To add an agent: pick the next
# free octet + MAC, add a block, rebuild, then provision
# /var/lib/<name>/secrets/<name>.env by hand (see mkAgent.nix).
let
  mkAgent = import ./mkAgent.nix;
in
{
  imports = [
    ./common.nix

    # Penny — personal assistant (Slack + Telegram). Agent #1.
    (mkAgent {
      name = "penny";
      subnetOctet = 101;
      mac = "02:00:00:00:00:02";
      # Default home channel: the Telegram DM with jjmachan (chat 322721507).
      homeChannelVar = "TELEGRAM_HOME_CHANNEL";
      homeChannelDefault = "322721507";
      # "anthropic" predates the switch to openai-codex; kept for parity.
      extraDependencyGroups = [ "messaging" "anthropic" ];
      extraPackages = pkgs: [ pkgs.ffmpeg ];
    })

    # Iris — guide for friends and family exploring what AI agents can do,
    # mainly in their WhatsApp groups (Baileys bridge on a dedicated number;
    # groups and DM allowlists live in iris.env). Agent #3. She has no access
    # to jjmachan's accounts, which is why she is a separate agent from Penny.
    # Retired 2026-11-12 with her state deleted, revived 2026-11-23 on her
    # old octet and MAC: nothing stale was left behind to pick up.
    # Persona checked in (iris/soul.md), seeded ONCE on first boot.
    (mkAgent {
      name = "iris";
      subnetOctet = 103;
      mac = "02:00:00:00:00:04";
      soulFile = ./iris/soul.md;
      # GPT-6.2 Astra (account-gated; same ChatGPT Pro login as Penny). The
      # hermes pin Penny uses predates GPT-6.2, so Iris runs the newer one.
      model = "openai-codex/gpt-6.2-astra";
      hermesInput = "hermes-agent-next";
      whatsappBridge = true;
      # Her conventions: one folder per chat with a PLAYBOOK.md she writes
      # and maintains from her own read of that chat.
      workspaceFiles."AGENTS.md" = ./iris/AGENTS.md;
      # No env-var equivalents: an empty WHATSAPP_REPLY_PREFIX is ignored, so
      # the "☤ Hermes Agent" header on every reply can only be dropped here.
      # Unlisted DMs get silence rather than a pairing code.
      # One shared session per group, not one per person: she is the
      # family's assistant, so Amma's follow-up builds on Appa's question.
      # display: in a group only her answers should land, not "📚 Reading
      # skill…" notes or busy acks; and a message that arrives while she is
      # still answering waits its turn instead of cutting the answer off
      # (interrupt left "Your request was not processed" in the chat).
      # Only seeded with the canonical config: an existing install needs the
      # same block added to its live config.yaml by hand.
      extraConfigYaml = ''
        whatsapp:
          reply_prefix: ""
          unauthorized_dm_behavior: ignore
        group_sessions_per_user: false
        display:
          busy_input_mode: queue
          busy_ack_enabled: false
          platforms:
            whatsapp:
              tool_progress: "off"
              interim_assistant_messages: false
              long_running_notifications: false
      '';
    })

    # Retired 2026-11-12, state deleted: Alfred (agent #2, octet 102, MAC
    # ...:03). Don't reuse the name; a new agent takes the next free octet
    # and MAC (104, ...:05).
  ];
}
