#!/bin/bash

#####
# This script looks for an image in OpenStack and if not found, downloads from
# S3 bucket, and then uploads to OpenStack
#####

set -e

bucket_name=openhpc-images
convert_raw=false
forced_image_id=""
download_dir="$(pwd)"
help=false
keep=false

while getopts ":b:i:khrd:" Option
do
  case $Option in
    b ) bucket_name="$OPTARG";;
    i ) forced_image_id="$OPTARG";;
    k ) keep=true ;;
    r ) convert_raw=true ;;
    d ) download_dir="$OPTARG";;
    h | * ) help=true ;;
  esac
done
shift $((OPTIND - 1))

if $help || [ -z "$1" ]; then
echo "Usage: $0 [-h] [-b BUCKET_NAME] [-d DOWNLOAD_DIR] [-i FORCED_IMAGE_ID] [-k] [-r] IMAGE_NAME [MORE_CREATE_OPTIONS...]

This script looks for an image in OpenStack and if not found, downloads from
S3 bucket, and then uploads to OpenStack.
It can convert the downloaded image to raw before uploading it.
It checks image integrity based on properties on the source S3 object.
It sets image properties for best performance.

It is safe to call it repeatedly, for instance in case of a download or upload failure,
or to check the image has the expected contents.

Options:

  -h  show this help message
  -b  bucket name to download image from (defaults to $bucket_name)
  -d  download and convert files in this directory
  -i  let OpenStack choose a new image_id (in case there is a conflict)
  -k  keep downloaded and intermediate files
  -r  convert the image to raw before creating it

  MORE_CREATE_OPTIONS are options passed to openstack image create, eg. '--shared'
"
exit
fi

image_name="$1"
shift

image_url="https://leafcloud.store/swift/v1/AUTH_f39848421b2747148400ad8eeae8d536/$bucket_name/$image_name"
raw_sha512=$(curl -sS -I "$image_url" | grep x-object-meta-stackhpc-image-sha512 | sed 's/.*: //;s/\r//')
qcow2_sha512=$(curl -sS -I "$image_url" | grep x-object-meta-stackhpc-qcow2-sha512 | sed 's/.*: //;s/\r//')
image_id=$(curl -sS -I "$image_url" | grep x-object-meta-stackhpc-image-id | sed 's/.*: //;s/\r//')
sbom_url=$(curl -sS -I "$image_url" | grep x-object-meta-stackhpc-sbom-url | sed 's/.*: //;s/\r//')

if $convert_raw && ! which qemu-img &> /dev/null; then
  echo "E: needs qemu-img to convert qcow2 to raw"
  exit 1
fi

download_file="$download_dir/$image_name"

if $convert_raw; then
  disk_format=raw
  expected_sha512="$raw_sha512"
  upload_file="$download_dir/$image_name.raw"
else
  disk_format=qcow2
  expected_sha512="$qcow2_sha512"
  upload_file="$download_file"
fi
if [ -n "$forced_image_id" ]; then
  expected_image_id="$forced_image_id"
else
  expected_image_id="$image_id"
fi

echo "Checking if image $image_name exists in OpenStack..."
image_exists=$(openstack image list --name "$image_name" -f value -c Name)

if [ -n "$image_exists" ]; then
  target_image_format="$(openstack image show "${image_name}" -f value -c disk_format)"
  target_image_id="$(openstack image show "${image_name}" -f value -c id)"
  target_image_sha512="$(openstack image show -f json -c properties "${image_name}" | jq -r .properties.os_hash_value)"
  if [ "$target_image_format" != "$disk_format" ]; then
    echo "Image $image_name already exists in OpenStack but in unexpected disk format $target_image_format vs expected $disk_format"
    exit 1
  elif [ "$target_image_sha512" != "$expected_sha512" ]; then
    echo "Image $image_name already exists in OpenStack in $disk_format disk format with unexpected $target_image_sha512 vs expected $expected_sha512"
    exit 1
  elif [ "$target_image_id" != "$expected_image_id" ]; then
    echo "Image $image_name already exists in OpenStack in $disk_format disk format with id $target_image_id vs expected $expected_image_id"
    exit 1
  fi
  echo "Image $image_name already exists in OpenStack (disk format $disk_format, id $expected_image_id, checksum $target_image_sha512)."
  exit 0
fi

echo "Image $image_name not found in OpenStack"

# Try resuming from converted file
if $convert_raw && [ -f "$upload_file" ]; then
  echo "Found file $upload_file. Checking its integrity..."
  if sha512sum -c <<<"$raw_sha512 $upload_file" &> /dev/null; then
    echo " Checksum OK"
  else
    echo " Checksum failed: removing $upload_file"
    [ -f "$upload_file" ] && rm "$upload_file"
  fi
fi

# Try resuming from downloaded file
if ! ($convert_raw && [ -f "$upload_file" ]) && [ -f "$download_file" ]; then
  echo "Found file $download_file. Checking its integrity..."
  if sha512sum -c <<<"$qcow2_sha512 $download_file" &> /dev/null; then
    echo " Checksum OK"
  else
    echo " Checksum failed: removing $download_file"
    [ -f "$download_file" ] && rm "$download_file"
  fi
fi

# Download
if ! [ -f "$upload_file" ] && ! [ -f "$download_file" ]; then
  echo "Getting $image_name it from S3..."
  wget -O "$download_file" "$image_url" --progress=dot:giga
  echo "Checking its integrity..."
  if sha512sum -c <<<"$qcow2_sha512 $download_file"; then
    echo " Checksum OK"
  else
    if [ -f "$download_file" ]; then
      echo " Checksum failed: removing $download_file"
      rm "$download_file";
    fi
    exit 1
  fi
fi

# Convert
if $convert_raw && [ ! -f "$upload_file" ]; then
  echo "Converting image $image_name to raw disk format..."
  qemu-img convert -O raw "$download_file" "$upload_file"
  echo "Checking its integrity..."
  if sha512sum -c <<<"$raw_sha512 $upload_file"; then
    echo " Checksum OK"
  else
    if [ -f "$upload_file" ]; then
      echo " Checksum failed: removing $upload_file"
      rm "$upload_file";
    fi
    exit 1
  fi
fi

echo "Uploading image $image_name to OpenStack..."
set -x
openstack image create --file "$upload_file" --disk-format "$disk_format" --id "$expected_image_id" "$image_name" --progress "$@"
set +x
echo "Image $image_name has been uploaded to OpenStack."

target_image_sha512="$(openstack image show -f json -c properties "${image_name}" | jq -r '.properties.os_hash_value')"
if [ "$target_image_sha512" != "$expected_sha512" ]; then
  echo "Uploaded Image $image_name in $disk_format format has unexpected $target_image_sha512 vs expected $expected_sha512"
  exit 1
fi

openstack image set \
  --property "stackhpc_sbom=$sbom_url" \
  --property "stackhpc_original_image_id=$image_id" \
  --property "stackhpc_original_image_sha512=$raw_sha512" \
  "$image_name" || true

mydir="$(realpath "$(dirname "$0")")"
"$mydir/image-set-properties.sh" "$expected_image_id"

if ! $keep; then
  echo "Cleaning files..."
  if [ -f "$download_file" ]; then rm "$download_file"; fi
  if [ -f "$upload_file" ]; then rm "$upload_file"; fi
fi
