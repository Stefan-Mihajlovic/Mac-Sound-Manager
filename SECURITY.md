# Security

This is pre-1.0 software. Security fixes target the latest development release;
older builds do not receive separate maintenance.

For a suspected vulnerability, contact the maintainer privately through
[stefanmihajlovic.com/contact](https://stefanmihajlovic.com/contact/).
Include the affected version, reproduction steps and potential impact. Please do not
post exploit details, private audio, credentials or sensitive logs in a public issue.
There is no guaranteed response time or bug bounty program.

The app processes selected application audio locally. It does not transmit audio,
write recordings or include analytics. Audio capture uses macOS permission controls;
preferences and named presets are stored locally in UserDefaults.

Development downloads are locally signed and are not Apple-notarized. The source,
build instructions and release checksums are available for inspection.
