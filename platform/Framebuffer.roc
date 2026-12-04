## A Roc-owned, packed 160 by 160 WASM-4 frame.
import Host

Framebuffer := { bytes : List(U8) }.{
	width : I32
	width = 160

	height : I32
	height = 160

	bytes_per_row : I32
	bytes_per_row = width // 4

	byte_count : U64
	byte_count = I32.to_u64_wrap(bytes_per_row * height)

	## An unallocated frame. Call clear before drawing.
	new : () -> Framebuffer
	new = || { bytes: [] }

	clear : Framebuffer -> Framebuffer
	clear = |{ bytes }| {
		var $bytes = bytes
		if $bytes.is_empty() {
			$bytes = List.with_capacity(byte_count)
			while $bytes.len() < byte_count {
				$bytes = $bytes.append(0)
			}
		} else {
			var $index = 0
			while $index < byte_count {
				$bytes = write_byte($bytes, $index, 0)
				$index = $index + 1
			}
		}
		{ bytes: $bytes }
	}

	## Color indices are zero-based, matching the packed WASM-4 format.
	pixel : Framebuffer, I32, I32 -> U8
	pixel = |{ bytes }, x, y| {
		byte = read_byte(bytes, byte_index(x, y))
		shift = I32.to_u8_wrap((x % 4) * 2)
		byte.shr_zf_wrap(shift).bitwise_and(3)
	}

	set_pixel : Framebuffer, I32, I32, U8 -> Framebuffer
	set_pixel = |{ bytes }, x, y, color| {
		index = byte_index(x, y)
		shift = I32.to_u8_wrap((x % 4) * 2)
		byte = read_byte(bytes, index)
		updated = byte.bitwise_and(255 - U8.shl_wrap(3, shift)).bitwise_or(color.bitwise_and(3).shl_wrap(shift))
		{ bytes: write_byte(bytes, index, updated) }
	}

	byte_index : I32, I32 -> U64
	byte_index = |x, y|
		if x >= 0 and x < width and y >= 0 and y < height {
			I32.to_u64_wrap(y * bytes_per_row + x // 4)
		} else {
			crash "framebuffer coordinate out of bounds"
		}

	write_byte : List(U8), U64, U8 -> List(U8)
	write_byte = |bytes, index, updated|
		match List.set(bytes, index, updated) {
			Ok(next) => next
			Err(_) => crash "framebuffer coordinate out of bounds"
		}

	present! : Framebuffer => {}
	present! = |{ bytes }| Host.present_frame!(bytes)

	read_byte : List(U8), U64 -> U8
	read_byte = |bytes, index|
		match bytes.get(index) {
			Ok(byte) => byte
			Err(_) => crash "framebuffer byte out of bounds"
		}
}

expect {
	frame = Framebuffer.clear(Framebuffer.new())
	first = Framebuffer.set_pixel(frame, 0, 0, 3)
	second = Framebuffer.set_pixel(first, 1, 0, 2)
	cleared = Framebuffer.clear(second)
	Framebuffer.pixel(frame, 0, 0) == 0 and
		Framebuffer.pixel(first, 1, 0) == 0 and
			Framebuffer.pixel(second, 0, 0) == 3 and
				Framebuffer.pixel(second, 1, 0) == 2 and
					Framebuffer.pixel(cleared, 0, 0) == 0 and
						Framebuffer.pixel(cleared, 1, 0) == 0
}
