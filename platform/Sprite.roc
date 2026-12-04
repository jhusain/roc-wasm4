## Sprites for drawing to the WASM-4 framebuffer.
##
## A [Sprite] is simply a list of bytes encoded with either 1 bit per pixel (`BPP1`)
## or 2 bits per pixel (`BPP2`), along with information about how to read the
## pixel data.
##
## [Refer to the WASM-4 docs for more information](https://wasm4.org/docs/guides/sprites)
import Framebuffer
import Host

## Represents a [sprite](https://en.wikipedia.org/wiki/Sprite_(computer_graphics))
## for drawing to the screen.
Sprite := {
	data : List(U8),
	bpp : [BPP1, BPP2],
	stride : U32,
	region : { src_x : U32, src_y : U32, width : U32, height : U32 },
}.{
	Flags :: { bits : U32 }.{
		default : () -> Flags
		default = || { bits: 0 }

		flip_x : Flags -> Flags
		flip_x = |{ bits }| { bits: bits.bitwise_or(2) }

		flip_y : Flags -> Flags
		flip_y = |{ bits }| { bits: bits.bitwise_or(4) }

		rotate : Flags -> Flags
		rotate = |{ bits }| { bits: bits.bitwise_or(8) }

		to_u32 : Flags -> U32
		to_u32 = |{ bits }| bits
	}

	## A subregion of a [Sprite].
	SubRegion : { src_x : U32, src_y : U32, width : U32, height : U32 }

	## Create a [Sprite] to be drawn or [blit](https://en.wikipedia.org/wiki/Bit_blit)
	## to the screen.
	##
	## ```
	## fruit_sprite = Sprite.new({
	##     data: [0x00, 0xa0, 0x02, 0x00, 0x0e, 0xf0, 0x36, 0x5c, 0xd6, 0x57, 0xd5, 0x57, 0x35, 0x5c, 0x0f, 0xf0],
	##     bpp: BPP2,
	##     width: 8,
	##     height: 8,
	## })
	## ```
	new : { data : List(U8), bpp : [BPP1, BPP2], width : U32, height : U32 } -> Sprite
	new = |{ data, bpp, width, height }| {
		data,
		bpp,
		stride: width,
		region: {
			src_x: 0,
			src_y: 0,
			width,
			height,
		},
	}

	## Draw a [Sprite] to the framebuffer.
	##
	## ```
	## Sprite.blit!(fruit_sprite, { x: 0, y: 0, flags: Sprite.Flags.default().flip_x().rotate() })
	## ```
	##
	## [Refer to the WASM-4 docs for more information](https://wasm4.org/docs/reference/functions#blit-spriteptr-x-y-width-height-flags)
	blit! : Sprite, { x : I32, y : I32, flags : Flags } => {}
	blit! = |sprite, { x, y, flags }| {
		{ src_x, src_y, width, height } = sprite.region

		format = match sprite.bpp {
			BPP1 => 0
			BPP2 => 1
		}

		combined = format + Flags.to_u32(flags)

		Host.blit_sub!(sprite.data, x, y, width, height, src_x, src_y, sprite.stride, combined)
	}

	## Draw into a Roc-owned framebuffer using the given WASM-4 draw colors.
	blit_to : Sprite, Framebuffer, { x : I32, y : I32, flags : Flags, colors : List(U8) } -> Framebuffer
	blit_to = |sprite, frame, { x, y, flags, colors }| {
		{ src_x, src_y, width, height } = sprite.region
		bits = Flags.to_u32(flags)
		rotate = bits.bitwise_and(8) != 0
		flip_x = (bits.bitwise_and(2) != 0) != rotate
		flip_y = bits.bitwise_and(4) != 0
		{ start_x, end_x, start_y, end_y } = if rotate {
			{ start_x: I32.max(0, -y), end_x: I32.min(U32.to_i32_wrap(width), Framebuffer.height - y), start_y: I32.max(0, -x), end_y: I32.min(U32.to_i32_wrap(height), Framebuffer.width - x) }
		} else {
			{ start_x: I32.max(0, -x), end_x: I32.min(U32.to_i32_wrap(width), Framebuffer.width - x), start_y: I32.max(0, -y), end_y: I32.min(U32.to_i32_wrap(height), Framebuffer.height - y) }
		}
		var $frame = frame
		var $row = start_y
		while $row < end_y {
			source_y = src_y + (
				if flip_y {
					height - 1 - I32.to_u32_wrap($row)
				} else {
					I32.to_u32_wrap($row)
				}
			)
			var $col = start_x
			while $col < end_x {
				source_x = src_x + (
					if flip_x {
						width - 1 - I32.to_u32_wrap($col)
					} else {
						I32.to_u32_wrap($col)
					}
				)
				index = source_y * sprite.stride + source_x
				code = match sprite.bpp {
					BPP1 => sprite_code(sprite.data, index, 8, 1)
					BPP2 => sprite_code(sprite.data, index, 4, 2)
				}
				color = read_byte(colors, U8.to_u64(code))
				if color != 0 {
					dx = x + (
						if rotate {
							$row
						} else {
							$col
						}
					)
					dy = y + (
						if rotate {
							$col
						} else {
							$row
						}
					)
					$frame = Framebuffer.set_pixel($frame, dx, dy, color - 1)
				}
				$col = $col + 1
			}
			$row = $row + 1
		}
		$frame
	}

	sprite_code = |bytes, index, pixels_per_byte, bit_depth| {
		byte = read_byte(bytes, U32.to_u64(index // pixels_per_byte))
		shift = U32.to_u8_wrap((pixels_per_byte - 1 - index % pixels_per_byte) * bit_depth)
		byte.shr_zf_wrap(shift).bitwise_and(
			if bit_depth == 1 {
				1
			} else {
				3
			},
		)
	}

	read_byte = |bytes, index|
		match bytes.get(index) {
			Ok(byte) => byte
			Err(_) => crash "sprite index out of bounds"
		}

	## Creates a [Sprite] referencing a subregion of the current [Sprite].
	## This will return an error if the subregion does not fit in the current [Sprite].
	##
	## ```
	## sub_sprite_result = Sprite.sub(sprite, { src_x: 20, src_y: 0, width: 20, height: 20 })
	## ```
	##
	## Note: If your program should never generate an invalid subregion,
	## [sub_or_crash] enables avoiding the result and simpler code.
	sub : Sprite, SubRegion -> Try(Sprite, [OutOfBounds])
	sub = |sprite, sub_region| {
		current_region = sprite.region

		out_of_bound_x = sub_region.src_x + sub_region.width > current_region.width
		out_of_bound_y = sub_region.src_y + sub_region.height > current_region.height

		if out_of_bound_x or out_of_bound_y {
			Err(OutOfBounds)
		} else {
			new_region = {
				src_x: current_region.src_x + sub_region.src_x,
				src_y: current_region.src_y + sub_region.src_y,
				width: sub_region.width,
				height: sub_region.height,
			}
			Ok({ ..sprite, region: new_region })
		}
	}

	## Equivalent to the [sub] function, but will crash on error.
	## This is really useful for static sprite sheet data that needs subSprites extracted.
	##
	## ```
	## sub_sprite = Sprite.sub_or_crash(sprite, { src_x: 20, src_y: 0, width: 20, height: 20 })
	## ```
	##
	## Warning: Will crash if the subregion is not contained within the sprite.
	sub_or_crash : Sprite, SubRegion -> Sprite
	sub_or_crash = |sprite, sub_region|
		match Sprite.sub(sprite, sub_region) {
			Ok(s) => s
			Err(OutOfBounds) => {
				crash "out of bounds subregion when generating subsprite"
			}
		}
}
