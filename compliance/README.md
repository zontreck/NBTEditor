# Encryption and export compliance

What NBT Editor encrypts, how to answer Apple's questions about it, and the
papers that go with the answers. Rules read on 26 December 2026. This was
prepared from the source code and the published rules, not by a lawyer; whoever
publishes the app is responsible for the answers.

## In short

- The app uses encryption, all of it standard, but not only Apple's own. So
  Apple wants **one document, and only if the app is sold in France**: the French
  encryption declaration.
- A US classification (CCATS) is not needed for Apple. Apple asks for it when an
  app has proprietary algorithms, and this one has none.
- The US rules also have a short yearly report, by email, that doesn't go
  through Apple.

| File | What it is for |
|---|---|
| [france-form-answers.md](france-form-answers.md) | the answers for the French form, in French, ready to paste |
| [france-brochure-technique.pdf](france-brochure-technique.pdf) | to attach to the French form: technical brochure |
| [france-brochure-commerciale.pdf](france-brochure-commerciale.pdf) | to attach to the French form: commercial brochure |
| [us-self-classification-report.csv](us-self-classification-report.csv) | the yearly US report, to complete |

None of these is the French declaration itself: that is what the French agency
ANSSI sends back after the form.

## Answers for App Store Connect

App Information > App Encryption Documentation > **+**. The words can differ.

| Question | Answer |
|---|---|
| Which type of encryption algorithms does the app implement? | **Standard encryption algorithms instead of, or in addition to, using or accessing the encryption within Apple's operating system** |
| Will the app be available in France? | **No**. Yes only with the declaration at hand |

Don't choose "None of the algorithms mentioned above": that is for apps that
leave encryption to Apple's system.

If Apple wants a description, this can be pasted:

> NBT Editor is a file editor. Encryption only protects its connections and
> verifies licenses. It connects to its server with HTTPS (TLS). A file that the
> user sends to another device of their own on the local network is encrypted
> with ChaCha20-Poly1305 (RFC 8439), with keys from X25519 (RFC 7748) and HKDF
> (RFC 5869), authenticated with HMAC-SHA-256 (RFC 2104). Licenses are verified
> with Ed25519 (RFC 8032). All algorithms are published standards; they are
> implemented by open-source libraries in the app. There are no proprietary
> algorithms, and the source code is public:
> https://git.zontreck.com/AstaraCreations/NBTEditor

### Info.plist

**The app launches without France** (decided on 26 December 2026). Apple then
needs no document, so `ITSAppUsesNonExemptEncryption` is false in
`ios/Runner/Info.plist` and `macos/Runner/Info.plist`, and App Store Connect
doesn't ask with each upload. That is only right as long as France is left out
under Pricing and Availability, for the iOS and the Mac app.

To add France later:

1. Get the declaration (below) and upload it to App Store Connect.
2. Once Apple approves it, it shows a code. Set `ITSAppUsesNonExemptEncryption`
   to true and `ITSEncryptionExportComplianceCode` to that code, in both files.
   The iOS and the Mac app may each get their own.
3. Release that version, and only then add France.

## What the app encrypts

| For | Algorithms | Key | Implemented by |
|---|---|---|---|
| Connections to the server (`lib/astara/api.dart`) | TLS 1.2 or 1.3; which algorithms, the app and the server agree on: usually AES-GCM or ChaCha20-Poly1305 with ECDHE | 128 or 256 bits | BoringSSL, a part of Flutter |
| Sending a file to a device of the same account on the same network (`lib/astara/channel.dart`) | ChaCha20-Poly1305 | 256 bits | Dart package `cryptography` |
| Agreeing on the keys for that | X25519, HKDF-SHA-256 | 256 bits | same |
| Proving that both devices belong to the account (`channel.dart`, `nearby.dart`) | HMAC-SHA-256 | 256 bits | same |
| Verifying the server's signature on a license (`ticket.dart`) | Ed25519, verifying only | 256 bits | same |
| Turning the device's identifier into a code (`device.dart`) | SHA-256 | none | same |
| Keeping the sign-in (`vault.dart`) | the system's own: Keychain on Apple devices, the systems' counterparts elsewhere | | the system |

- Purchases and iCloud are encrypted by Apple's or Google's own software.
- **The user's files are not encrypted on the device.** Nobody can choose or
  change the encryption, and other programs can't use it.
- How the two devices greet each other is the app's own arrangement of these
  standard parts, not a named standard such as TLS. It is described in
  `lib/astara/channel.dart`, which is public. That matters: the US rules call a
  protocol non-standard only when it was neither adopted by a standards body
  nor published. **So keep the repository public.** If it ever becomes private,
  publish that description elsewhere first, or Apple's answer and the US
  classification have to be looked at again.

## France

French law wants software with encryption to be declared to ANSSI by whoever
supplies it. It isn't only about Apple: it also covers offering the app to
people in France elsewhere.

1. Open the [form](https://demarche.numerique.gouv.fr/commencer/declaration-relative-a-un-moyen-de-cryptologie)
   and sign in or make an account. It is free and only in French.
2. Fill it in with [france-form-answers.md](france-form-answers.md), and attach
   the two brochures. The form also has a template for a statement
   (*attestation*) to sign and attach.
3. ANSSI can take up to about two months, and may ask questions by email.
4. Upload the *attestation de déclaration* it sends to App Store Connect. Apple
   says it reviews documents in about two business days.

## United States

- Classification: **ECCN 5D992.c**, mass market software, self-classified under
  15 CFR 740.17(b)(1). It is sold to everybody through app stores, and is
  neither a cryptographic library nor network infrastructure.
- Yearly report: the regulation's text (740.17(e)(3)) speaks of mass market
  *components* and certain software, while BIS's own guidance asks for a report
  for every self-classified item. Sending it costs nothing, so that is the safe
  choice. Fill in the CSV and email it to crypt-supp8@bis.doc.gov and
  enc@nsa.gov, with the subject "self-classification report".
- When: by **1 February** after the year in which a version with this encryption
  (1.5.0 or later) was first offered outside the US and Canada. If that was in
  2026, that is 1 February 2027. In later years without changes, an email that
  nothing has changed is enough.
- The CSV can't have commas inside of an entry, nor empty ones. Don't commit it
  with your phone number and address: this repository is public.
- The same goes for the Android and desktop apps, which have the same encryption.

## When to look at this again

When the app gets another algorithm, a new purpose for one, encrypted files, or
another way to connect.

## Sources

- Apple: [which documents](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption),
  [overview](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance),
  [Info.plist keys](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
- France: [ANSSI](https://cyber.gouv.fr/reglementation/reglementation-identite-confiance-numerique/controles-reglementaires-cryptographie/controle-moyen-de-cryptologie/)
- US: [740.17](https://www.law.cornell.edu/cfr/text/15/740.17),
  [definitions](https://www.law.cornell.edu/cfr/text/15/772.1),
  [the report's format](https://www.law.cornell.edu/cfr/text/15/appendix-Supplement_No_8_to_part_742),
  [BIS on mass market](https://www.bis.gov/learn-support/encryption-controls/mass-market)
