"""Writes the Android resource values Firebase reads at start (same names the Google Gradle plugin uses)."""
import base64, json, os
from xml.sax.saxutils import escape

app = os.environ["APP"]
j = json.loads(base64.b64decode(os.environ["GS"]))
client = next(c for c in j["client"] if c["client_info"]["android_client_info"]["package_name"] == f"com.shuela.{app}")
values = {
    "google_app_id": client["client_info"]["mobilesdk_app_id"],
    "gcm_defaultSenderId": j["project_info"]["project_number"],
    "google_api_key": client["api_key"][0]["current_key"],
    "project_id": j["project_info"]["project_id"],
    "google_storage_bucket": j["project_info"].get("storage_bucket", ""),
}
rows = "\n".join(f'    <string name="{k}" translatable="false">{escape(v)}</string>' for k, v in values.items())
with open(f"apps/{app}/android/app/src/main/res/values/firebase.xml", "w", encoding="utf-8") as f:
    f.write(f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n{rows}\n</resources>\n')
print("firebase.xml written for", app)
