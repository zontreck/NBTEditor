# Answers for the French form

For the *Déclaration relative à un moyen de cryptologie*. French labels are the
form's; paste what is in the boxes. **You** marks what only you can fill in.
Don't save those answers here: this repository is public.

## Bénéficiaire (who declares)

| Field | Answer |
|---|---|
| Nature du bénéficiaire | *particulier* if the developer account is in your own name, *personne morale* if Astara Studios is a registered company |
| Nom, prénoms, nationalité, adresse, téléphone, adresse électronique | **You** |
| Est-elle également en charge des éléments techniques ? | Oui |

For a registered company that has never declared before, the form also requires
a document that presents the company and a register extract of less than three
months old.

## Informations générales sur le moyen (the product)

| Field | Answer |
|---|---|
| Marque de distribution | `Astara Studios` |
| Dénomination du moyen | `NBT Editor` |
| Version | `1.6`, or the version you submit |
| Référence commerciale | `com.zontreck.nbtedit` |
| Date de mise sur le marché | **You**: the day it goes, or went, on sale |
| Le bénéficiaire est-il le fabricant ? | Oui |
| Catégorie | Logiciel |

## Description générale du moyen

```
NBT Editor est un éditeur de fichiers destiné au grand public, pour iPhone, iPad, Android, macOS, Windows et Linux. Il ouvre, modifie et enregistre des fichiers aux formats NBT et SNBT, notamment ceux du jeu Minecraft. L'utilisateur peut envoyer le fichier ouvert à un autre de ses propres appareils. La cryptologie est accessoire : elle protège les communications de l'application et vérifie les licences. L'application ne chiffre pas les fichiers enregistrés sur l'appareil.
```

**Fonction principale** (one choice): *Envoi, stockage, réception d'informations
(terminal de communication, logiciel de gestion, etc.)*. No choice fits a file
editor exactly; this is the nearest.

## Description des fonctionnalités cryptographiques

```
1. Connexions au serveur de l'éditeur (compte, licence, transfert facultatif de fichiers) : HTTPS avec TLS 1.2 ou 1.3, au moyen de la bibliothèque BoringSSL intégrée à Flutter.
2. Envoi direct d'un fichier entre deux appareils d'un même compte sur le même réseau local : échange de clés éphémères X25519, authentification mutuelle par HMAC-SHA-256 au moyen d'un secret propre au compte, dérivation des clés par HKDF-SHA-256, puis chiffrement authentifié ChaCha20-Poly1305 avec une clé par sens de communication.
3. Vérification de la signature Ed25519 des licences émises par le serveur. L'application ne signe rien.
4. Empreinte SHA-256 d'un identifiant de l'appareil, pour limiter la version d'essai.
5. Conservation de la session dans le coffre du système d'exploitation (Trousseau d'Apple, par exemple).
Tous les algorithmes sont publics et normalisés. L'utilisateur ne peut ni les choisir ni les modifier, et ils ne sont pas accessibles à d'autres logiciels. Le code source est public : https://git.zontreck.com/AstaraCreations/NBTEditor
```

**Catégories**: Authentification, Intégrité, Confidentialité, Signature (all
four; the app only verifies signatures).

**Protocoles sécurisés**: SSL/TLS, and *Autre(s)*:

```
Protocole propre à l'application pour l'envoi direct entre deux appareils sur le réseau local, publié avec le code source et composé uniquement d'algorithmes normalisés : X25519 (RFC 7748), HMAC-SHA-256 (RFC 2104), HKDF (RFC 5869) et ChaCha20-Poly1305 (RFC 8439). Il est décrit dans la brochure technique.
```

## Algorithmes cryptographiques

One block of the form for each line.

| Algorithme | Mode | Taille de clé | Fonction |
|---|---|---|---|
| `ChaCha20-Poly1305` | `AEAD` | `256 bits` | `Chiffrement et intégrité des fichiers envoyés entre appareils ; TLS` |
| `AES` | `GCM` | `128 ou 256 bits` | `Chiffrement et intégrité des connexions TLS` |
| `X25519` | `ECDH éphémère` | `256 bits` | `Échange de clés entre appareils ; TLS` |
| `HKDF-SHA-256` | `NA` | `256 bits` | `Dérivation des clés de chiffrement` |
| `HMAC-SHA-256` | `NA` | `256 bits` | `Authentification mutuelle des appareils` |
| `Ed25519` | `Vérification seulement` | `256 bits` | `Vérification de la signature des licences` |
| `SHA-256` | `NA` | `NA` | `Empreinte de l'identifiant de l'appareil` |

## Pièces à joindre (attachments)

| Field | File |
|---|---|
| Brochure commerciale | [france-brochure-commerciale.pdf](france-brochure-commerciale.pdf) |
| Brochure technique (Datasheet) | [france-brochure-technique.pdf](france-brochure-technique.pdf) |
| Manuel utilisateur, Guide administrateur | leave empty: there are none |
| Attestation relative aux informations fournies | **You**: the form's template, signed |
