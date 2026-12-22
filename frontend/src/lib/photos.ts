/**
 * Photos are made smaller in the browser before upload, as the app does
 * (flutter product_form_repository.dart): the long side up to 2000 px,
 * proportions kept, JPEG 90 %. The server still checks type, size and pixels
 * and stores its own 1600 px JPEG (backend/internal/images).
 */
export const PHOTO_SIDE = 2000;
export const PHOTO_QUALITY = 0.9;

/** The size that fits into side×side with the same proportions; a smaller picture keeps its size. */
export function fitSize(width: number, height: number, side = PHOTO_SIDE): { width: number; height: number } {
  if (width <= side && height <= side) return { width, height };
  const k = side / Math.max(width, height);
  return { width: Math.max(1, Math.round(width * k)), height: Math.max(1, Math.round(height * k)) };
}

/**
 * A smaller JPEG of a big photo; a photo within 2000 px is sent as it is. When
 * the browser cannot read the picture, the original goes and the server decides.
 * The browser turns the picture by its EXIF orientation; the new file has no EXIF.
 */
export async function shrinkPhoto(file: File): Promise<File> {
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file, { imageOrientation: "from-image" });
  } catch {
    return file;
  }
  try {
    const size = fitSize(bitmap.width, bitmap.height);
    if (size.width === bitmap.width && size.height === bitmap.height) return file;
    const canvas = document.createElement("canvas");
    canvas.width = size.width;
    canvas.height = size.height;
    const ctx = canvas.getContext("2d");
    if (!ctx) return file;
    ctx.fillStyle = "#fff"; // a transparent PNG over white, as on the server
    ctx.fillRect(0, 0, size.width, size.height);
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(bitmap, 0, 0, size.width, size.height);
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, "image/jpeg", PHOTO_QUALITY));
    if (!blob) return file;
    return new File([blob], file.name.replace(/\.[^.]*$/, "") + ".jpg", { type: "image/jpeg" });
  } finally {
    bitmap.close();
  }
}
