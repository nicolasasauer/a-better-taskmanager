# Microsoft Store

Everything the Store listing needs, kept in the repository so it is reviewed like code:

| Path | Contents |
|---|---|
| `listing.md` | Name, descriptions, features, search terms, captions – English and German |
| `screenshots/en/`, `screenshots/de/` | 1920 × 1080 screenshots, rendered from the scripted demo |
| `images/en/`, `images/de/` | Store display images: 1:1 box art (2160 × 2160), 2:3 poster (1440 × 2160) and 16:9 hero art (3840 × 2160, shown behind the title) |

The screenshots come from `app/tool/readme_screenshots_test.dart` (group "store"), like the README pictures:
`cd app && flutter test tool/readme_screenshots_test.dart --update-goldens`. The display images are drawn
by `python3 tools/make_store_images.py` (needs Pillow and Flutter's Roboto font).

## First submission (once, in Partner Center)

The first submission has to be made in Partner Center; later versions are uploaded by the release workflow
(planned, see `docs/CONCEPT.md`). Name: **GlassTask** (formerly *Afterlag*, before that *A Better Taskmanager*; see "Renaming" below).

1. **Package:** run the Release workflow (Actions → Release), download the `windows` artifact and upload
   `glasstask-<version>-windows-x64.msix` under *Packages*. It carries the identity from the
   repository variables `MSIX_IDENTITY_NAME`, `MSIX_PUBLISHER` and `MSIX_PUBLISHER_DISPLAY_NAME`, and is
   unsigned on purpose: the Store signs it.
2. **Store listings:** Partner Center can import listings from a CSV file. Export the (empty) listing once
   (*Store listings → Export listings*), fill in the columns from `listing.md`, put the CSV and the folder
   `screenshots/` in one folder and import it (*Import listings*). Without CSV: copy the texts from
   `listing.md` into both languages (English, German) and upload the screenshots of each language.
   Under *Store display images*, upload `images/<lang>/box-art-1x1.png` (1:1 box art) and
   `images/<lang>/poster-2x3.png` (2:3 poster art); under *Trailers and additional assets*, upload
   `images/<lang>/hero-16x9.png` as the 16:9 hero art. The Store uses them on Windows and Xbox tiles and in
   search results. App icon / Store logo: `docs/icon.png` (1024 × 1024).
3. **Properties:**
   - Category: *Utilities & tools*, subcategory none.
   - Privacy policy: answer **"Yes, my product uses personal information"** and give
     `https://glasstask.nicolas-iot.eu/privacy` (covers the app: no account, no telemetry, local history
     only). The app sends nothing anywhere, but it *accesses* data that can identify a person – user names
     of process owners, command lines and file paths, network addresses – and "access" alone counts in the
     App Developer Agreement. Answering "No" risks failing certification.
   - Website: `https://glasstask.nicolas-iot.eu/`; support: `https://github.com/nicolasasauer/glasstask/issues`.
   - Product declarations: works with keyboard and mouse.
   - System requirements: *Minimum* – nothing (it runs on any 64-bit Windows 10/11 PC, and a minimum
     would only show a warning); *Recommended* – Keyboard and Mouse (hover values and the held charts need
     a pointer; touch works too). No memory, DirectX or video-memory entries.
4. **Restricted capability `runFullTrust`:** the package runs as a normal desktop app. Justification to give:
   *"A task manager has to read and manage the processes of the whole system (list processes, end, suspend,
   set priority and CPU cores, find file locks). This is not possible from an app container."*
5. **Age ratings:** IARC questionnaire, category *Utility*: no violence, no user interaction, no sharing of
   location, no purchases – results in the lowest rating.
6. **Pricing and availability:** free, all markets, visible in the Store.
7. **Submit for certification.** It usually takes 1–3 days.

The background service `tm-agent` is not part of the MSIX yet; the zip on the GitHub release contains it.

## After the first release

Later versions go to the Store from the Release workflow: its job *Submit to Microsoft Store (optional)* uploads the release's MSIX
with the Microsoft Store CLI (`msstore publish`) and submits it for certification. It runs after the GitHub
release, never on a dry run, and only when the variable below is set. Set up once:

1. **Entra ID app:** Partner Center → *Account settings → User management → Microsoft Entra applications* →
   create (or add) an application with the role **Manager**, and create a key for it (the client secret).
2. **Repository secrets** (GitHub → Settings → Secrets and variables → Actions): `AZURE_AD_TENANT_ID`
   (tenant ID), `AZURE_AD_CLIENT_ID` (the app's client ID), `AZURE_AD_CLIENT_SECRET` (its key) and
   `SELLER_ID` (Partner Center → *Account settings → Legal info*, "Seller ID").
3. **Repository variable** `MSSTORE_PRODUCT_ID`: the app's Store ID (12 characters, starting with `9`),
   under *Product identity* in Partner Center.

Instead of repository values, the secrets and the variable can live in the environment **`microsoft-store`**
(Settings → Environments). The Windows build only reads its values and creates no deployment there; the Store
job is the deployment – for example to approve each submission there. Turn the workflow input *Submit to the
Microsoft Store* off to build the MSIX for the GitHub release only; the Store job is then skipped.

While `MSSTORE_PRODUCT_ID` is set, the MSIX is never signed with `MSIX_CERTIFICATE_BASE64`: the Store signs it.
Each release needs a higher version than the one in the Store, which a new release always has. A submission
that is still in certification blocks the next one; the job then fails and can be re-run later. The Store CLI
updates free apps only (as this one is).

**Don't edit the next submission by hand in Partner Center.** A submission created or changed there (even an
"Update" left as a draft) can't be updated, deleted or committed through the API: the job then fails with
*"Ingestion API can only update, delete, and commit submissions that are created through the API"*. While it
is in certification, wait until it is published; a draft left over, delete it in Partner Center. Then re-run
the job. Listing changes (texts, screenshots) are best made while no submission is pending, or in the same
manual submission – and the next release creates its own submission again.

## Renaming (Afterlag → GlassTask)

Same steps as the first rename below, with the new name: reserve **GlassTask** under *Manage app names*,
upload a package whose manifest display name is *GlassTask*, set the product name in both listings
(`listing.md`), and replace the display images (`python3 tools/make_store_images.py`) and any screenshot
that shows the old name. The package identity stays the same. *Properties*: website and privacy policy
point to `glasstask.nicolas-iot.eu`; `afterlag.` and `taskmanager.` keep redirecting there.

## Renaming (A Better Taskmanager → Afterlag)

The app was renamed because "Better Task Manager" is another product's name. The package identity stays the
same, so installed copies keep updating; only names change.

1. Partner Center → the app → *Product management → Manage app names*: reserve **Afterlag** (optionally also a
   longer title such as "Afterlag: Why was my PC slow?" – the listing's product name must be a reserved name).
2. Upload a package built after the rename: its display name in the manifest is *Afterlag*, and the Store
   rejects a package whose display name is not reserved for the app.
3. In both listings, set the product name to *Afterlag* (texts in `listing.md`) and update the screenshots and
   display images if they show the old name.
4. *Properties*: website and privacy policy now point to `afterlag.nicolas-iot.eu`. Keep the old
   `taskmanager.nicolas-iot.eu` redirecting there, so older links keep working.
5. Once the new name is live, the old reserved name can be released.
