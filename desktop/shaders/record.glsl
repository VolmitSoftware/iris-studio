/// Where the section starts, in blocks.
uniform Section { vec4 at; } section;

in uvec2 record;

ivec3 cellOf() {
  ivec3 cell = ivec3(record.x & 63u, record.x >> 12, (record.x >> 6) & 63u);
  cell.xz += ivec2(section.at.xz);
  return cell;
}
