///|
/// A file asset as the Rive exporter numbers it. Images, fonts, audio and
/// scripts share one list, so an Image keeps its index when a file has others.
#derive(ToJson)
pub struct AssetInfo {
  /// Exported FileAsset.assetId. The slot itself is this entry's index.
  asset_id : UInt32
  name : String
  /// False for fonts, audio and scripts, which still hold global slots.
  image : Bool
  /// Size recorded in the file. Only images carry one.
  width : Double
  height : Double
  /// Embedded byte count. Zero means the file only references the asset.
  bytes : Int32
}

///|
priv struct FileAsset {
  kind : Int32
  info : AssetInfo
  /// In-band bytes. Empty when the file only references the asset.
  data : Bytes
  filter : Int32
  wrap_x : Int32
  wrap_y : Int32
}

///|
fn uint_field(obj : @rive.RivObject, key : Int32, fallback : UInt32) -> UInt32 {
  match obj.props.get(key) {
    Some(@rive.Uint(v)) => v
    _ => fallback
  }
}

///|
/// Empty file asset ID used by image nodes and property overrides.
const EMPTY_ASSET_ID : UInt32 = 0xFFFF_FFFFU

///|
fn asset_id(selection : Int32?) -> UInt32 {
  match selection {
    Some(slot) => slot.reinterpret_as_uint()
    None => EMPTY_ASSET_ID
  }
}

///|
/// Fonts, audio and images share the file asset table.
fn is_image_asset(assets : Array[FileAsset], slot : Int32) -> Bool {
  assets.get(slot) is Some({ info: { image: true, .. }, .. })
}

///|
/// These belong to the file, never to an artboard, and claim no component slot.
fn is_file_asset_record(kind : Int32) -> Bool {
  match kind {
    105 | 106 | 141 | 406 | 529 | 642 | 649 | 970 | 1071 => true
    _ => false
  }
}

///|
/// Number file assets the way rive-runtime resolves them: every asset written
/// after a Backboard takes the next index whatever its kind, so fonts, audio
/// and scripts hold slots too. A FileAssetContents supplies bytes to the asset
/// written before it. ManifestAsset (642) joins no backboard list.
fn collect_assets(objects : Array[@rive.RivObject]) -> Array[FileAsset] {
  let assets : Array[FileAsset] = []
  let contents : Array[Bytes] = []
  let mut backboard = false
  let mut bound = false
  for obj in objects {
    match obj.kind {
      23 => backboard = true
      105 | 141 | 406 | 649 | 529 | 1071 | 970 =>
        if backboard {
          let image = obj.kind == 105
          assets.push({
            kind: obj.kind,
            info: {
              asset_id: uint_field(obj, 204, 0U),
              name: text(obj, 203),
              image,
              width: if image {
                number(obj.props.get(208), 0.0)
              } else {
                0.0
              },
              height: if image {
                number(obj.props.get(207), 0.0)
              } else {
                0.0
              },
              bytes: 0,
            },
            data: b"",
            filter: int_field(obj, 1073, 0),
            wrap_x: int_field(obj, 1074, 0),
            wrap_y: int_field(obj, 1075, 0),
          })
          contents.push(b"")
          bound = true
        }
      106 =>
        if bound {
          match obj.props.get(212) {
            Some(@rive.Blob(data)) => contents[contents.length() - 1] = data
            _ => ()
          }
        }
      1 | 31 | 53 | 642 => bound = false
      _ => ()
    }
  }
  Array::makei(assets.length(), fn(i) {
    let asset = assets[i]
    let data = if asset.info.image || asset.kind == 141 {
      contents[i]
    } else {
      b""
    }
    { ..asset, data, info: { ..asset.info, bytes: data.length(), }, }
  })
}
