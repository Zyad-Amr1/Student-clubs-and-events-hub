"""Gallery validation and scoped write behavior on isolated PostgreSQL."""

import base64
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from pydantic import ValidationError
from sqlalchemy.orm import Session

from app.clubs.gallery_router import GalleryUpload
from app.main import app
from app.models.club import Club
from test_event_creation import (
    draft_client,
    draft_test_engine,
    grant_admin,
    scenario,
    synthetic_test_password_hash,
)


def _image(color="red", size=(500, 400), format="PNG"):
    with BytesIO() as output:
        Image.new("RGB", size, color).save(output, format=format)
        return base64.b64encode(output.getvalue()).decode()


@pytest.mark.parametrize(
    "payload",
    ["not-base64", _image(size=(2049, 1)), _image(format="GIF")],
)
def test_gallery_upload_rejects_invalid_image(payload):
    with pytest.raises(ValidationError):
        GalleryUpload(image_base64=payload)


def test_gallery_upload_normalizes_to_bounded_jpeg():
    value = GalleryUpload(image_base64=_image()).image_base64
    assert value.startswith("data:image/jpeg;base64,")
    with Image.open(BytesIO(base64.b64decode(value.split(",", 1)[1]))) as photo:
        assert photo.format == "JPEG"
        assert max(photo.size) == 384


def test_club_gallery_lifecycle_keeps_logo_and_enforces_club_scope(
    draft_client, draft_test_engine, scenario
):
    ids = scenario["ids"]
    headers = scenario["headers"]
    owner = headers["owner"]
    student = headers["student"]
    affairs = headers["affairs"]
    grant_admin(draft_test_engine, ids["club"], ids["owner"])
    grant_admin(draft_test_engine, ids["other"], ids["owner"])
    path = f"/api/v1/clubs/{ids['club']}/gallery"
    other = f"/api/v1/clubs/{ids['other']}/gallery"
    inactive = f"/api/v1/clubs/{ids['inactive']}/gallery"
    with Session(draft_test_engine) as db:
        db.get(Club, ids["club"]).logo_url = "https://example.edu/logo.png"
        db.commit()

    assert draft_client.get(path).status_code == 401
    assert draft_client.get(path, headers=affairs).status_code == 403
    assert draft_client.get(inactive, headers=student).status_code == 404
    assert draft_client.get(path, headers=student).json() == {"images": []}

    image = {"image_base64": _image()}
    assert draft_client.post(path, headers=student, json=image).status_code == 404
    assert draft_client.post(path, headers=affairs, json=image).status_code == 403
    invalid = draft_client.post(
        path, headers=owner, json={"image_base64": "invalid-gallery-content"},
    )
    assert invalid.status_code == 422
    assert "invalid-gallery-content" not in invalid.text
    created = draft_client.post(path, headers=owner, json=image)
    assert created.status_code == 201, created.text
    photo = created.json()
    assert photo["position"] == 1
    assert draft_client.get(path, headers=student).json() == {"images": [photo]}
    photo_path = f"{path}/{photo['id']}"
    wrong_path = f"{other}/{photo['id']}"
    replacement = {"image_base64": _image(color="blue", format="JPEG")}
    assert draft_client.put(wrong_path, headers=owner, json=replacement).status_code == 404
    assert draft_client.delete(wrong_path, headers=owner).status_code == 404
    assert draft_client.put(photo_path, headers=student, json=replacement).status_code == 404
    assert draft_client.delete(photo_path, headers=student).status_code == 404

    updated = draft_client.put(photo_path, headers=owner, json=replacement)
    assert updated.status_code == 200, updated.text
    assert updated.json()["id"] == photo["id"]
    assert updated.json()["image_url"] != photo["image_url"]
    assert draft_client.delete(photo_path, headers=owner).status_code == 204
    assert draft_client.get(path, headers=student).json() == {"images": []}
    assert draft_client.get(path.removesuffix("/gallery"), headers=student).json()[
        "club"
    ]["logo_url"] == "https://example.edu/logo.png"


def test_concurrent_uploads_cannot_exceed_six_photos(
    draft_client, draft_test_engine, scenario
):
    ids = scenario["ids"]
    owner = scenario["headers"]["owner"]
    grant_admin(draft_test_engine, ids["club"], ids["owner"])
    path = f"/api/v1/clubs/{ids['club']}/gallery"
    image = {"image_base64": _image()}
    for _ in range(5):
        assert draft_client.post(path, headers=owner, json=image).status_code == 201

    def upload():
        with TestClient(app) as client:
            return client.post(path, headers=owner, json=image).status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        one, two = pool.submit(upload), pool.submit(upload)
        assert sorted([one.result(timeout=20), two.result(timeout=20)]) == [201, 409]
    saved = draft_client.get(path, headers=owner).json()["images"]
    assert len(saved) == 6
    assert [photo["position"] for photo in saved] == [1, 2, 3, 4, 5, 6]
