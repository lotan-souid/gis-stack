#!/bin/bash
# GeoServer entrypoint wrapper.
#
# The image's own startup replaces users.xml and roles.xml with a template
# whenever GEOSERVER_ADMIN_PASSWORD is set, deleting every other user and role.
# On an existing data directory this script updates only the admin's password
# from .env, then starts GeoServer without that variable. On a fresh data
# directory the image's normal setup runs unchanged.
#
# Any failure leaves users.xml as it was and GeoServer still starts.

users="${GEOSERVER_DATA_DIR%/}/security/usergroup/default/users.xml"
admin="${GEOSERVER_ADMIN_USER:-admin}"

update_admin_password() {
  local tmp new hash name
  tmp=$(mktemp -d) || return 1
  new="$users.new"

  # Let the image hash the password, writing to scratch files instead of the
  # data directory.
  USERS_XML="$tmp/users.xml" ROLES_XML="$tmp/roles.xml" \
    bash /opt/update_credentials.sh "$admin" "$GEOSERVER_ADMIN_PASSWORD" >/dev/null
  hash=$(grep -o 'digest1:[A-Za-z0-9+/=]*' "$tmp/users.xml")
  rm -rf "$tmp"
  [ "${#hash}" -gt 40 ] || { echo "could not hash the password"; return 1; }

  name=$(printf '%s' "$admin" | sed 's/[][\.*^$|]/\\&/g')
  cp -p "$users" "$new" &&
    sed -i "\|<user [^>]*name=\"$name\"|s|password=\"[^\"]*\"|password=\"$hash\"|" "$new" &&
    grep -qF "$hash" "$new" &&
    mv "$new" "$users" && return 0

  rm -f "$new"
  echo "user '$admin' not found in users.xml, or the file is not writable"
  return 1
}

if [ -f "$users" ]; then
  if [ -n "$GEOSERVER_ADMIN_PASSWORD" ]; then
    if update_admin_password; then
      echo "entrypoint: password of '$admin' set from the environment; other users and roles kept"
    else
      echo "entrypoint: WARNING: admin password NOT updated; users.xml left unchanged"
    fi
  fi
  unset GEOSERVER_ADMIN_PASSWORD
fi

exec bash /opt/startup.sh
