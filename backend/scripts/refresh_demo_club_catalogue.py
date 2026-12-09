"""Safely refresh the known synthetic personal-demo club catalogue.

Default mode is read-only. Applying changes requires an existing, hash-verified
custom-format PostgreSQL backup. The script only updates known seeded club
content, its matching approved request and its generated gallery images; it
never deletes or reassigns user, event, reservation, application, interview or
administrator records.

Connection settings are read from standard libpq PG* environment variables.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import os
import sys
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import psycopg
from psycopg import sql


ROOT = Path(__file__).resolve().parents[2]
PROTECTED_INNOVATRONICS_ID = "ca3dbdfb-7cba-4c1c-8adf-b10af3d4f336"
BACKUP_SHA256 = "e58571884b2217028ce7343ae40ae86aeed632dd3848119b9cbd9409d6ddbc94"


@dataclass(frozen=True)
class ClubSpec:
    source_name: str
    source_category: str
    source_description: str
    source_events: tuple[str, str]
    source_logo_sha256: str
    source_gallery_sha256: tuple[str, str, str]
    name: str
    category: str
    description: str
    gallery_assets: tuple[str, str, str]


CLUBS = (
    ClubSpec(
        source_name="Campus Beats",
        source_category="Arts",
        source_description=(
            "A home for student musicians, vocalists and stage crews. Members "
            "learn rehearsal practice, collaborate across genres and produce "
            "informal campus performances."
        ),
        source_events=("Open Mic Soundcheck", "Student Jam Session"),
        source_logo_sha256="06a55f0599cb67ff2db6d9e80db3ca78472d306024cfc2b820327740b540ca72",
        source_gallery_sha256=(
            "c635d687250aab4a6ddf2f5062626dbc1617374b795b91666a454ecf1bd79db5",
            "2498457746de11a28213b3d46402cb2aba19a96a7c67adc36d9b573a7d8224c3",
            "0c2bc25fe258696f817aad24c3b4fa9973a7e6f26fa4bd26353240b8a3f5bffe",
        ),
        name="Campus Music and Performance Collective",
        category="Arts",
        description=(
            "A student community for musicians, vocalists and stage crews to "
            "rehearse, collaborate across genres and create campus performances. "
            "Illustrative CampusConnect demo content."
        ),
        gallery_assets=(
            "arts.jpg",
            "collaborative-workshop.jpg",
            "entrepreneurship.jpg",
        ),
    ),
    ClubSpec(
        source_name="CodeCraft",
        source_category="Tech",
        source_description=(
            "A project-based programming club that pairs students to build useful "
            "software, review each other's code and prepare for campus hackathons."
        ),
        source_events=("Pair Programming Lab", "Campus Hack Night"),
        source_logo_sha256="f476385836a6035158302affa1785b9d5d55679ffff701bf81213d47ea02c421",
        source_gallery_sha256=(
            "8210f9b4ca354d96adcb64665b6b06f7fa44aeb2e3e2aa73d300ac5cf588d2ea",
            "951645ab6f032228b172f9f7fc98142766d470e8e9fdfc63d9ae3fd795c57358",
            "8924efa49a0e914aae7fb369aea037d2d614a8f8fb10a6cf7e59ebf8a47eebb8",
        ),
        name="IEEE Student Branch",
        category="Tech",
        description=(
            "Illustrative CampusConnect demo listing for peer learning across "
            "programming, electronics and student engineering projects. No official "
            "IEEE or ECU chapter affiliation is claimed."
        ),
        gallery_assets=(
            "technology.jpg",
            "engineering.jpg",
            "collaborative-workshop.jpg",
        ),
    ),
    ClubSpec(
        source_name="CyberShield",
        source_category="Tech",
        source_description=(
            "A student community for defensive cybersecurity, digital hygiene and "
            "team preparation for university technical competitions through "
            "simulated scenarios."
        ),
        source_events=("Digital Safety Clinic", "Defensive Puzzle Relay"),
        source_logo_sha256="175a1e1956daf57ab07343a2e91d66f0069a5845f5fbe5b60ea37640567fcfd1",
        source_gallery_sha256=(
            "ee9991f9d79602d2b7cb15c501309d0bf2e1fecd84734bd56dafa7d94fcb29e9",
            "f676c90bd87c30b9490b95702b38335010f2fd7d588639ab31e58239389d80c6",
            "145abc2d7ec950840cabb9d94b83e44f182e067aa64bab7b27830c64894bacfa",
        ),
        name="Cybersecurity and Digital Safety Society",
        category="Tech",
        description=(
            "A student group exploring defensive cybersecurity, digital safety "
            "and responsible technology through peer learning and practical "
            "workshops. Illustrative CampusConnect demo content."
        ),
        gallery_assets=(
            "technology.jpg",
            "collaborative-workshop.jpg",
            "social-impact.jpg",
        ),
    ),
    ClubSpec(
        source_name="ECU Athletics",
        source_category="Sports",
        source_description=(
            "A recreational sports club that runs accessible football and "
            "basketball sessions, practical fitness workshops and student-led "
            "training groups."
        ),
        source_events=("Basketball Skills Clinic", "Five-a-Side Kickoff"),
        source_logo_sha256="1b253db1e56d110f10d622c3391176ad3b7a33935c379ff6407efd28d3c1617a",
        source_gallery_sha256=(
            "89e8a44966f6c1a933cc6ec90ccffaaf2b647aa9a35500aad0e2d6c8b89e04ba",
            "5dda62f2f445e8f599490b7251ce14ccc5bda262d2673a0b19449d15b878eac1",
            "6dadf86aaa40ed1f739e649724079785569f3511b11de09a1487a888a92591fb",
        ),
        name="Campus Sports and Recreation",
        category="Sports",
        description=(
            "An illustrative campus demo club for accessible sports sessions, "
            "fitness workshops and student-led recreational teams."
        ),
        gallery_assets=(
            "sports.jpg",
            "social-impact.jpg",
            "collaborative-workshop.jpg",
        ),
    ),
    ClubSpec(
        source_name="ECU Creative Arts",
        source_category="Arts",
        source_description=(
            "A studio community for student photographers, graphic designers and "
            "curators. Members develop visual projects through critique sessions, "
            "collaborative shoots and campus exhibitions."
        ),
        source_events=("Campus Photo Walk", "Poster Design Critique"),
        source_logo_sha256="90bb88075790ac8780c704c6d68a37941713e82d19999b81298e8b70092a8fd3",
        source_gallery_sha256=(
            "395a9b3afd6a7f1143bcb34bffafde684810575062f9d1f66d52bbd0b29b8242",
            "a5b9e9ffefdf0eec23de82f2e823fae00e0e6a140e6b75e544404249ad2cde6c",
            "b204de8ccad5d9a0e6829cab7491d3353047d8d7c3d8f90fe37e7edd8c0d1688",
        ),
        name="Campus Creative Arts Collective",
        category="Arts",
        description=(
            "A creative community for photography, design and visual storytelling "
            "through collaborative projects, critique sessions and exhibitions. "
            "Illustrative CampusConnect demo content."
        ),
        gallery_assets=(
            "arts.jpg",
            "entrepreneurship.jpg",
            "collaborative-workshop.jpg",
        ),
    ),
    ClubSpec(
        source_name="ECU Motorsports",
        source_category="Engineering",
        source_description=(
            "A hands-on automotive engineering club focused on vehicle design, "
            "workshop practice and the manufacturing decisions behind student "
            "race projects."
        ),
        source_events=("Chassis Design Review", "Manufacturing Open Lab"),
        source_logo_sha256="3a150ea01c42d6eb32590c9abbddb47fab2ddc91db3895c1faefabe3b0546828",
        source_gallery_sha256=(
            "de72d1a426435c36a02d156a6427930f9d8ec6ddc236f80594a92e50b0547255",
            "92b5fe5e9e038b0f2d673f6c2dbdb075a1455632df45c76d578d1c163c9e1f40",
            "cae49313fa8a4022e99a364d8858c0fa27f6dd7824642a343c19a08740a38dca",
        ),
        name="Campus Automotive Engineering Society",
        category="Engineering",
        description=(
            "A hands-on engineering community for automotive design, prototyping "
            "and manufacturing practice through student projects and workshops. "
            "Illustrative CampusConnect demo content."
        ),
        gallery_assets=(
            "engineering.jpg",
            "robotics-prototype.jpg",
            "technology.jpg",
        ),
    ),
    ClubSpec(
        source_name="Green Engineers",
        source_category="Engineering",
        source_description=(
            "An interdisciplinary club that studies renewable energy, efficient "
            "design and practical sustainability improvements for the campus."
        ),
        source_events=("Solar Prototype Studio", "Campus Energy Walk"),
        source_logo_sha256="8469729ba2f599213fdda7b7838e5dde88792a767f7100af21782b1c62ec1e69",
        source_gallery_sha256=(
            "3435bf5c7899c8241e06052a6cc91676e5568b45922a27d6f73333481c344d8c",
            "7fd4db55c02833a2bc5e99bce740fd9af564e51e9fd6b12bf7f4d05692b6a2e3",
            "0eb8ec3ec5a1865634c6c45105894188863f2676c316c4fb0761adbab040a092",
        ),
        name="Enactus",
        category="Social Impact",
        description=(
            "Illustrative CampusConnect demo listing for student-led social "
            "enterprise and sustainability projects. No official Enactus or ECU "
            "chapter affiliation is claimed."
        ),
        gallery_assets=(
            "social-impact.jpg",
            "entrepreneurship.jpg",
            "collaborative-workshop.jpg",
        ),
    ),
)


AIESEC = {
    "name": "AIESEC",
    "category": "Leadership",
    "description": (
        "Illustrative CampusConnect demo listing for student leadership, "
        "intercultural exchange and community projects. No official AIESEC or ECU "
        "chapter affiliation is claimed."
    ),
}


def _sha(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _backup_digest(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _gallery_data(spec: ClubSpec) -> tuple[str, str, str]:
    rows: list[str] = []
    for filename in spec.gallery_assets:
        path = ROOT / "mobile" / "assets" / "images" / "gallery" / filename
        if not path.is_file():
            raise RuntimeError(f"Required local demo artwork is missing: {path}")
        encoded = base64.b64encode(path.read_bytes()).decode("ascii")
        rows.append(f"data:image/jpeg;base64,{encoded}")
    return tuple(rows)  # type: ignore[return-value]


def _json_rows(cur: psycopg.Cursor[Any], table: str, where: str, params: tuple[Any, ...]):
    query = sql.SQL(
        "SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text), '[]'::jsonb)::text "
        "FROM public.{} AS t WHERE "
    ).format(sql.Identifier(table)) + sql.SQL(where)
    cur.execute(query, params)
    return cur.fetchone()[0]


def _outside_catalogue_fingerprint(cur: psycopg.Cursor[Any]) -> dict[str, str]:
    cur.execute(
        "SELECT table_name FROM information_schema.tables "
        "WHERE table_schema='public' AND table_type='BASE TABLE' "
        "AND table_name NOT IN ('clubs','club_requests','club_gallery_images') "
        "ORDER BY table_name"
    )
    result: dict[str, str] = {}
    for (table,) in cur.fetchall():
        rows = _json_rows(cur, table, "TRUE", ())
        result[table] = hashlib.sha256(rows.encode("utf-8")).hexdigest()
    return result


def _protected_innovatronics_fingerprint(cur: psycopg.Cursor[Any]) -> dict[str, str]:
    club_id = uuid.UUID(PROTECTED_INNOVATRONICS_ID)
    return {
        "club": _json_rows(cur, "clubs", "t.id=%s", (club_id,)),
        "request": _json_rows(cur, "club_requests", "t.club_id=%s", (club_id,)),
        "gallery": _json_rows(cur, "club_gallery_images", "t.club_id=%s", (club_id,)),
    }


def _event_titles(cur: psycopg.Cursor[Any], club_id: uuid.UUID) -> tuple[str, ...]:
    cur.execute(
        "SELECT title FROM events WHERE club_id=%s ORDER BY starts_at,id",
        (club_id,),
    )
    return tuple(row[0] for row in cur.fetchall())


def _linked_counts(cur: psycopg.Cursor[Any], club_id: uuid.UUID) -> dict[str, int]:
    tables = {
        "events": "events",
        "applications": "membership_applications",
        "interviews": "interview_days",
        "gallery": "club_gallery_images",
        "requests": "club_requests",
        "administrators": "club_administrators",
    }
    result: dict[str, int] = {}
    for label, table in tables.items():
        cur.execute(
            sql.SQL("SELECT count(*) FROM {} WHERE club_id=%s").format(
                sql.Identifier(table)
            ),
            (club_id,),
        )
        result[label] = cur.fetchone()[0]
    return result


def _find_club(cur: psycopg.Cursor[Any], *names: str):
    cur.execute(
        "SELECT id,name,category,description,approval_status::text,is_active,logo_url "
        "FROM clubs WHERE name = ANY(%s) ORDER BY id",
        (list(names),),
    )
    rows = cur.fetchall()
    if len(rows) != 1:
        raise RuntimeError(f"Expected exactly one catalogue row for {names!r}.")
    return rows[0]


def _request(cur: psycopg.Cursor[Any], club_id: uuid.UUID):
    cur.execute(
        "SELECT id,name,name_key,description,category,logo_url,status,student_id "
        "FROM club_requests WHERE club_id=%s ORDER BY id",
        (club_id,),
    )
    rows = cur.fetchall()
    if len(rows) != 1:
        raise RuntimeError("A synthetic demo club must have one linked request row.")
    return rows[0]


def _assert_seed_state(cur: psycopg.Cursor[Any], spec: ClubSpec, row: tuple[Any, ...]):
    club_id, name, category, description, approval, is_active, logo = row
    source_state = name == spec.source_name
    target_state = name == spec.name
    if not source_state and not target_state:
        raise RuntimeError(f"Unexpected club name for preserved demo ID: {name!r}.")
    if approval != "approved" or not is_active:
        raise RuntimeError(f"Refusing to change non-active or unapproved club {name!r}.")
    if source_state:
        if category != spec.source_category or description != spec.source_description:
            raise RuntimeError(f"Club {name!r} no longer matches its verified seed data.")
        if logo is None or _sha(logo) != spec.source_logo_sha256:
            raise RuntimeError(f"Club {name!r} logo no longer matches the generated seed image.")
        if _event_titles(cur, club_id) != spec.source_events:
            raise RuntimeError(f"Club {name!r} has non-seed or changed event content; no write made.")
        expected_counts = {
            "events": 2,
            "applications": 3,
            "interviews": 1,
            "gallery": 3,
            "requests": 1,
            "administrators": 1,
        }
        if _linked_counts(cur, club_id) != expected_counts:
            raise RuntimeError(f"Club {name!r} has changed linked records; no write made.")
        request = _request(cur, club_id)
        req_id, req_name, _, req_description, req_category, req_logo, req_status, _ = request
        if (
            req_name != spec.source_name
            or req_description != spec.source_description
            or req_category != spec.source_category
            or req_status != "approved"
            or req_logo is None
            or _sha(req_logo) != spec.source_logo_sha256
        ):
            raise RuntimeError(f"Linked request for {name!r} no longer matches verified seed data.")
        cur.execute(
            "SELECT position,image_url FROM club_gallery_images WHERE club_id=%s ORDER BY position,id",
            (club_id,),
        )
        gallery = cur.fetchall()
        if len(gallery) != 3:
            raise RuntimeError(f"Club {name!r} gallery has unexpected rows.")
        for (position, image_url), expected in zip(
            gallery, spec.source_gallery_sha256, strict=True
        ):
            if position not in (1, 2, 3) or _sha(image_url) != expected:
                raise RuntimeError(
                    f"Club {name!r} gallery contains non-seed or changed content; no write made."
                )
    else:
        expected_gallery = _gallery_data(spec)
        if category != spec.category or description != spec.description or logo is not None:
            raise RuntimeError(f"Club {name!r} has changed since this catalogue update.")
        cur.execute(
            "SELECT position,image_url FROM club_gallery_images WHERE club_id=%s ORDER BY position,id",
            (club_id,),
        )
        gallery = cur.fetchall()
        if len(gallery) != 3 or tuple(row[1] for row in gallery) != expected_gallery:
            raise RuntimeError(f"Club {name!r} gallery differs from the approved local assets.")
        request = _request(cur, club_id)
        _, req_name, req_name_key, req_description, req_category, req_logo, req_status, _ = request
        expected_key = " ".join(spec.name.casefold().split())
        if (
            req_name != spec.name
            or req_name_key != expected_key
            or req_description != spec.description
            or req_category != spec.category
            or req_logo is not None
            or req_status != "approved"
        ):
            raise RuntimeError(f"Linked request for {name!r} differs from the approved content.")
    return club_id, source_state


def _validate_aiesec(cur: psycopg.Cursor[Any]):
    cur.execute(
        "SELECT id,name,description,category,approval_status::text,is_active,logo_url "
        "FROM clubs WHERE lower(name)='aiesec' ORDER BY id"
    )
    rows = cur.fetchall()
    if len(rows) > 1:
        raise RuntimeError("Multiple AIESEC catalogue rows exist; no write made.")
    if rows:
        row = rows[0]
        if (
            row[2] != AIESEC["description"]
            or row[3] != AIESEC["category"]
            or row[4] != "approved"
            or not row[5]
            or row[6] is not None
        ):
            raise RuntimeError("An existing AIESEC row differs from the illustrative demo entry.")
        return row[0], False
    return None, True


def _refresh(conn: psycopg.Connection[Any], apply: bool) -> tuple[int, int]:
    updated = 0
    added = 0
    with conn.cursor() as cur:
        cur.execute("SELECT version_num FROM alembic_version")
        revision = cur.fetchone()[0]
        if revision != "0015_event_rejection_reasons":
            raise RuntimeError(f"Unexpected database revision {revision!r}; no write made.")

        clubs: list[tuple[ClubSpec, uuid.UUID, bool]] = []
        for spec in CLUBS:
            row = _find_club(cur, spec.source_name, spec.name)
            club_id, source_state = _assert_seed_state(cur, spec, row)
            clubs.append((spec, club_id, source_state))

        inno = _protected_innovatronics_fingerprint(cur)
        other_tables = _outside_catalogue_fingerprint(cur)
        _, add_aiesec = _validate_aiesec(cur)

        if not apply:
            print(
                f"dry_run: 7 verified seeded club rows; {sum(source for _, _, source in clubs)} "
                f"need refresh; 21 verified generated gallery images; "
                f"AIESEC {'will be added' if add_aiesec else 'already present'}; "
                f"protected INNOVATRONICS and linked user/activity tables verified."
            )
            return 0, 0

        for spec, club_id, source_state in clubs:
            if not source_state:
                continue
            cur.execute(
                "UPDATE clubs SET name=%s,description=%s,category=%s,logo_url=NULL,updated_at=now() "
                "WHERE id=%s AND name=%s",
                (spec.name, spec.description, spec.category, club_id, spec.source_name),
            )
            if cur.rowcount != 1:
                raise RuntimeError(f"Club {spec.source_name!r} changed during the update.")
            cur.execute(
                "UPDATE club_requests SET name=%s,name_key=%s,description=%s,category=%s,logo_url=NULL "
                "WHERE club_id=%s AND name=%s AND status='approved'",
                (
                    spec.name,
                    " ".join(spec.name.casefold().split()),
                    spec.description,
                    spec.category,
                    club_id,
                    spec.source_name,
                ),
            )
            if cur.rowcount != 1:
                raise RuntimeError(f"Linked request for {spec.source_name!r} changed during the update.")
            pictures = _gallery_data(spec)
            cur.execute(
                "SELECT id,position FROM club_gallery_images WHERE club_id=%s ORDER BY position,id",
                (club_id,),
            )
            image_rows = cur.fetchall()
            for (image_id, position), data_url in zip(image_rows, pictures, strict=True):
                cur.execute(
                    "UPDATE club_gallery_images SET image_url=%s WHERE id=%s AND club_id=%s AND position=%s",
                    (data_url, image_id, club_id, position),
                )
                if cur.rowcount != 1:
                    raise RuntimeError("A verified generated gallery row changed during the update.")
            updated += 1

        if add_aiesec:
            club_id = uuid.uuid4()
            cur.execute(
                "INSERT INTO clubs (id,name,description,category,logo_url,approval_status,is_active,created_at,updated_at) "
                "VALUES (%s,%s,%s,%s,NULL,'approved',TRUE,now(),now())",
                (club_id, AIESEC["name"], AIESEC["description"], AIESEC["category"]),
            )
            added = 1

        if _protected_innovatronics_fingerprint(cur) != inno:
            raise RuntimeError("Protected INNOVATRONICS records changed; transaction rolled back.")
        if _outside_catalogue_fingerprint(cur) != other_tables:
            raise RuntimeError("A user or linked activity table changed; transaction rolled back.")
        for spec, club_id, _ in clubs:
            row = _find_club(cur, spec.name)
            verified_id, source_state = _assert_seed_state(cur, spec, row)
            if verified_id != club_id or source_state:
                raise RuntimeError("A preserved demo club ID or relationship changed; transaction rolled back.")
        _validate_aiesec(cur)
    return updated, added


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="Apply the verified targeted demo update.")
    parser.add_argument("--backup", type=Path, help="Path to the pre-update custom PostgreSQL dump.")
    parser.add_argument("--backup-sha256", help="Expected SHA-256 of that pre-update dump.")
    args = parser.parse_args()

    if args.apply:
        if args.backup is None or args.backup_sha256 is None:
            parser.error("--apply requires --backup and --backup-sha256.")
        if args.backup_sha256.casefold() != BACKUP_SHA256:
            parser.error("The supplied backup SHA-256 does not match the verified pre-update backup.")
        if not args.backup.is_file() or _backup_digest(args.backup) != BACKUP_SHA256:
            parser.error("The pre-update backup is missing or its SHA-256 does not match.")
    elif args.backup is not None or args.backup_sha256 is not None:
        parser.error("Backup arguments are only accepted together with --apply.")

    try:
        with psycopg.connect(connect_timeout=5) as conn:
            with conn.transaction():
                updated, added = _refresh(conn, args.apply)
        if args.apply:
            print(
                f"applied: updated {updated} verified seeded clubs and their existing generated gallery rows; "
                f"added {added} illustrative AIESEC catalogue entry; all user and activity tables unchanged."
            )
        return 0
    except Exception as error:
        print(f"catalogue update stopped safely: {type(error).__name__}: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
