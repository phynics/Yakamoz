# Yakamoz is a Gnostic client

[ADR 0006](0006-timeline-hosting-by-platform.md) amends this decision for an
iPhone target only. The Mac may supervise a separate Gnostic service.

Yakamoz is a Gnostic client first. The app opens on the network, Network turns are its main
activity, and a network-only user needs no LLM provider. This supersedes the "client mode"
framing in [ADR 0002](0002-embed-gnosticcore-consumer-client.md). The rest of ADR 0002
stands: Yakamoz embeds the public Gnostic client libraries and acts strictly as a consumer.

The client targets Gnostic's 0.5 contract (protocol major 3), which replaces the Ascendant
with Timelines, Runtime instances, Sessions, and Projects. The release of 0.5.0-rc.1
ended the temporary revision pin. Yakamoz now requires that exact version until #42
moves it to the final 0.5.0 release.

## Considered options

- **Stay on Gnostic 0.4.2**: rejected — a 0.4.2 client cannot talk to a protocol major 3
  Node, so every feature built on it would need rework.
- **Wait for `0.5.0-rc.1`**: rejected — nothing announces when it will land, and the client
  work should not wait for it.
- **Keep the client as one mode beside local chat**: rejected — it keeps the app organized
  around local chat, and a network-only user still meets provider setup.

## Consequences

Local chat was to stay until the client was proven against a real Node. The live tests now run
against one, and [ADR 0005](0005-remove-local-chat.md) removes local chat.

Apple Silicon builds include the Zenoh C library statically and default to the same
transport as new Nodes. MQTT remains available on both architectures. An old profile
without a transport always means MQTT, including when its port is nonstandard.

Newer releases can change the API. Moving the pin is
deliberate work with its own issue, and it follows the same steps as the original bump.
