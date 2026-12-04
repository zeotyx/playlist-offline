# Music provenance and permissions

Before this change, playlist import stored IDs and links but catalog matches dropped source and license metadata. Archive discovery searched general audio and accepted a broad Creative Commons URL prefix. Jamendo checked its download opt-in. Desktop recording lookup could run automatically after a catalog miss. The library used unversioned track records and stored only a provider label for downloaded audio.

The version 2 library adds a separate recording evidence map keyed by the existing track ID. Old entries with no evidence display unknown licensing. Existing file paths are retained and no mandatory destructive conversion runs. New playlist references can include original provider IDs and available Spotify ISRCs. Portable exports include text attribution for catalog audio and exclude raw user-supplied audio URLs.

Archive discovery searches general Internet Archive audio. Candidate records retain item and file identifiers, metadata and source links, collection membership, and item/file license evidence. Archive item metadata is uploader-reported. Jamendo downloads require its documented artist opt-in and a recognized license URL. Jamendo streaming uses the provider's separate streaming endpoint.

Creative Commons grants are evaluated by license family. Public Domain Mark is a label, and FMA-Limited, unsupported custom licenses, and unrecognized URL variants require further evidence before catalog download. Commercial or adaptation rights should be evaluated separately. The app does not independently check the uploader's chain of rights.

Archive and Jamendo receive candidate title and artist queries, and Archive receives item metadata requests. This change adds no backend or telemetry. Existing music services keep their existing credentials and requests. See [Archive metadata](https://archive.org/developers/md-read.html), [Jamendo tracks](https://developer.jamendo.com/v3.0/tracks), and [Creative Commons licenses](https://creativecommons.org/cc-licenses/).

## Provider and playlist boundaries

Playlist providers return normalized playlist metadata and entries. Archive and Jamendo implement the separate audio provider interface, returning candidate URLs together with recording evidence. Catalogs rechecks the recording evidence against the chosen download URL before starting a transfer.

When both sides supply valid ISRCs, equality takes precedence and a mismatch excludes the candidate. Otherwise a matching provider recording ID is preferred where it identifies an individual recording. Metadata matching requires the same normalized title and artist and a duration within three seconds. Version qualifiers are kept. Conflicting album metadata or multiple plausible candidates prompt for a selection. The documented Archive and Jamendo responses used here do not reliably include an ISRC, so many matches remain metadata based.

Portable Velocear JSON keeps provider and playlist references on tracks and stores historical attribution and structured evidence. Imported evidence cannot authorize a download because the export omits the audio transfer URL, and the downloader re-queries the provider. Legacy JSON uses the same format marker and can still be imported. Shared playlist links retain the source information exposed by their provider, which may omit license or recording identifiers.
