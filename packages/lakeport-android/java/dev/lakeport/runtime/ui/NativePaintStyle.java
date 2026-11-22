package dev.lakeport.runtime.ui;
import dev.lakeport.runtime.NativeFrameSnapshot;
import java.util.*;
/** Immutable paint facts copied from C. No evaluation, parsing, or interpolation. Field names are C names. */
public final class NativePaintStyle {
 public final NativeFrameSnapshot.Record source, visual;
 public final Typography typography;
 public final PaintFacts paint_facts;
 public static final class Typography {
  public final double font_css_px,line_height_css_px,ascent_css_px,descent_css_px,half_leading_css_px;
  Typography(NativeFrameSnapshot.Record r) {
   font_css_px=number(r,"font_css_px");line_height_css_px=number(r,"line_height_css_px");
   ascent_css_px=number(r,"ascent_css_px");descent_css_px=number(r,"descent_css_px");half_leading_css_px=number(r,"half_leading_css_px");
  }
 }
 public static final class PaintFacts {
  public final Typography typography,placeholder_typography;
  public final boolean has_placeholder_typography;
  public final List<Double> radii;
  public final String overflow_x,overflow_y;
  public final boolean clip_x,clip_y,user_scroll_x,user_scroll_y;
  public final double transform_origin_x,transform_origin_y,transform_origin_z,perspective_origin_x,perspective_origin_y,box_height,sticky_dx,sticky_dy,text_wrap_width;
  public final long effective_line_clamp;
  PaintFacts(NativeFrameSnapshot.Record r) {
   overflow_x=symbol(r,"overflow_x","LP_OVERFLOW_VISIBLE","LP_OVERFLOW_HIDDEN","LP_OVERFLOW_AUTO","LP_OVERFLOW_SCROLL","LP_OVERFLOW_CLIP");
   overflow_y=symbol(r,"overflow_y","LP_OVERFLOW_VISIBLE","LP_OVERFLOW_HIDDEN","LP_OVERFLOW_AUTO","LP_OVERFLOW_SCROLL","LP_OVERFLOW_CLIP");
   clip_x=flag(r,"clip_x");clip_y=flag(r,"clip_y");user_scroll_x=flag(r,"user_scroll_x");user_scroll_y=flag(r,"user_scroll_y");
   typography=new Typography(record(r,"typography"));has_placeholder_typography=flag(r,"has_placeholder_typography");
   placeholder_typography=has_placeholder_typography?new Typography(record(r,"placeholder_typography")):null;
   List<Double> corners=new ArrayList<>();for(Object x:(List<?>)required(r,"radii"))corners.add(((Number)x).doubleValue());
   if(corners.size()!=4)throw new IllegalArgumentException("invalid C radii");radii=Collections.unmodifiableList(corners);
   transform_origin_x=number(r,"transform_origin_x");transform_origin_y=number(r,"transform_origin_y");transform_origin_z=number(r,"transform_origin_z");
   perspective_origin_x=number(r,"perspective_origin_x");perspective_origin_y=number(r,"perspective_origin_y");
   box_height=number(r,"box_height");sticky_dx=number(r,"sticky_dx");sticky_dy=number(r,"sticky_dy");
   text_wrap_width=number(r,"text_wrap_width");effective_line_clamp=integer(r,"effective_line_clamp");
  }
 }
 public final int accent_color;
 public final String accent_color_mode;
 public final String align_content;
 public final String align_items;
 public final String align_self;
 public final double anim_delay_ms;
 public final String anim_direction;
 public final double anim_duration_ms;
 public final String anim_fill;
 public final boolean anim_fill_applied;
 public final double anim_iterations;
 public final String anim_name;
 public final NativeFrameSnapshot.Record anim_timing;
 public final int anim_under_bg;
 public final double anim_under_opacity;
 public final NativeFrameSnapshot.Record anim_under_transform;
 public final double aspect_ratio;
 public final boolean aspect_ratio_from_css;
 public final boolean author_bg;
 public final boolean author_color;
 public final boolean author_paint;
 public final NativeFrameSnapshot.Record backdrop_filter;
 public final boolean backface_hidden;
 public final int background_color;
 public final NativeFrameSnapshot.Record bg;
 public final double border_bottom;
 public final int border_bottom_color;
 public final String border_bottom_style;
 public final boolean border_box;
 public final double border_left;
 public final int border_left_color;
 public final String border_left_style;
 public final double border_right;
 public final int border_right_color;
 public final String border_right_style;
 public final double border_top;
 public final int border_top_color;
 public final String border_top_style;
 public final Length bottom;
 public final boolean break_anywhere;
 public final int caret_color;
 public final String caret_color_mode;
 public final NativeFrameSnapshot.Record clip_path;
 public final boolean has_clip_path;
 public final int color;
 public final long color_scheme_flags;
 public final NativeFrameSnapshot.Record color_value;
 public final int color_value_mirror;
 public final boolean color_value_valid;
 public final Length column_gap;
 public final String content;
 public final String cursor;
 public final NativeFrameSnapshot.Record custom;
 public final long decorations_in_effect;
 public final int decorations_color_in_effect;
 public final String decorations_style_in_effect;
 public final String decorations_thickness_kind_in_effect;
 public final Length decorations_thickness_in_effect;
 public final String display;
 public final String field_sizing;
 public final NativeFrameSnapshot.Record filter;
 public final Length flex_basis;
 public final String flex_direction;
 public final double flex_grow;
 public final double flex_shrink;
 public final boolean flex_wrap;
 public final String font_family;
 public final double font_size;
 public final long font_weight;
 public final String grid_area;
 public final long grid_area_count;
 public final List<?>  grid_areas;
 public final NativeFrameSnapshot.Record grid_auto_cols;
 public final boolean grid_auto_flow_column;
 public final boolean grid_auto_flow_dense;
 public final NativeFrameSnapshot.Record grid_auto_rows;
 public final long grid_col_end;
 public final long grid_col_span;
 public final long grid_col_start;
 public final NativeFrameSnapshot.Record grid_cols;
 public final long grid_row_end;
 public final long grid_row_span;
 public final long grid_row_start;
 public final NativeFrameSnapshot.Record grid_rows;
 public final boolean has_backdrop_filter;
 public final boolean has_column_gap;
 public final boolean has_filter;
 public final boolean has_gradient;
 public final boolean has_grid_auto_cols;
 public final boolean has_grid_auto_rows;
 public final boolean has_mask;
 public final boolean has_mix_blend_mode;
 public final boolean has_perspective;
 public final boolean has_row_gap;
 public final Length height;
 public final List<?>  individual_transform;
 public final List<?>  individual_transform_set;
 public final boolean isolation_isolate;
 public final boolean italic;
 public final String justify_content;
 public final String justify_items;
 public final String justify_self;
 public final Length left;
 public final double letter_spacing;
 public final long line_clamp;
 public final double line_height;
 public final String line_height_kind;
 public final Length margin_bottom;
 public final Length margin_left;
 public final Length margin_right;
 public final Length margin_top;
 public final NativeFrameSnapshot.Record mask;
 public final Length max_height;
 public final Length max_width;
 public final Length min_height;
 public final Length min_width;
 public final String mix_blend_mode;
 public final String object_fit;
 public final boolean object_fit_set;
 public final NativeFrameSnapshot.Record object_position;
 public final double opacity;
 public final long order;
 public final int outline_color;
 public final double outline_offset;
 public final String outline_style;
 public final double outline_width;
 public final boolean overflow_wrap_anywhere;
 public final String overflow_x;
 public final String overflow_y;
 public final Length padding_bottom;
 public final Length padding_left;
 public final Length padding_right;
 public final Length padding_top;
 public final double perspective;
 public final Length perspective_origin_x;
 public final Length perspective_origin_y;
 public final boolean pointer_events_none;
 public final String position;
 public final NativeFrameSnapshot.GradientRef precise_gradient;
 public final boolean preserve_3d;
 public final List<Length> radii;
 public final Length right;
 public final double root_ch_px;
 public final double root_font_size;
 public final Length row_gap;
 public final long shadow_count;
 public final List<?>  shadows;
 public final double tab_size;
 public final boolean tab_size_is_length;
 public final long tag_kind;
 public final String text_align;
 public final String text_align_last;
 public final long text_decoration;
 public final int text_decoration_color;
 public final boolean text_decoration_color_is_current;
 public final String text_decoration_skip_ink;
 public final String text_decoration_style;
 public final String text_decoration_thickness_kind;
 public final Length text_decoration_thickness;
 public final int text_emphasis_color;
 public final boolean text_emphasis_color_is_current;
 public final boolean text_emphasis_open;
 public final long text_emphasis_position;
 public final String text_emphasis_shape;
 public final String text_emphasis_str;
 public final Length text_indent;
 public final boolean text_overflow_ellipsis;
 public final long text_shadow_count;
 public final List<?> text_shadows;
 public final String text_transform;
 public final boolean text_underline_offset_auto;
 public final Length text_underline_offset;
 public final long text_underline_position;
 public final Length top;
 public final NativeFrameSnapshot.Record transform;
 public final String transform_box;
 public final NativeFrameSnapshot.Record transform_list;
 public final Length transform_origin_x;
 public final Length transform_origin_y;
 public final double transform_origin_z;
 public final NativeFrameSnapshot.Record transitions;
 public final String user_select;
 public final String vertical_align;
 public final Length vertical_align_len;
 public final boolean visible;
 public final String white_space;
 public final String white_space_collapse;
 public final Length width;
 public final long will_change_flags;
 public final boolean word_break_anywhere;
 public final double word_spacing;
 public final boolean direction_rtl;
 public final String writing_mode;
 public final String text_orientation;
 public final String overscroll_behavior_x;
 public final String overscroll_behavior_y;
 public final String scroll_behavior;
 public final double scroll_margin_bottom;
 public final double scroll_margin_left;
 public final double scroll_margin_right;
 public final double scroll_margin_top;
 public final Length scroll_padding_bottom;
 public final Length scroll_padding_left;
 public final Length scroll_padding_right;
 public final Length scroll_padding_top;
 public final String scroll_snap_align_x;
 public final String scroll_snap_align_y;
 public final String scroll_snap_axis;
 public final String scroll_snap_stop;
 public final String scroll_snap_strictness;
 public final long scrollbar_color_flags;
 public final String scrollbar_gutter;
 public final int scrollbar_thumb_color;
 public final int scrollbar_track_color;
 public final String scrollbar_width;
 public final String appearance;
 public final String break_after;
 public final String break_before;
 public final String break_inside;
 public final long column_count;
 public final String column_fill;
 public final int column_rule_color;
 public final boolean column_rule_color_is_current;
 public final String column_rule_style;
 public final double column_rule_width;
 public final String column_span;
 public final Length column_width;
 public final String css_clear;
 public final String css_float;
 public final long font_feature_count;
 public final List<?> font_features;
 public final String font_kerning;
 public final String font_optical_sizing;
 public final double font_stretch;
 public final String font_synthesis_small_caps;
 public final String font_synthesis_style;
 public final String font_synthesis_weight;
 public final String font_variant_caps;
 public final long font_variant_east_asian;
 public final String font_variant_alternates;
 public final long font_alt_feature_count;
 public final List<?> font_alt_features;
 public final String font_palette;
 public final NativeFrameSnapshot.Record font_palette_spec;
 public final long font_variant_ligatures;
 public final long font_variant_numeric;
 public final String font_variant_position;
 public final long font_variation_count;
 public final List<?> font_variations;
 public final String hyphens;
 public final String line_break;
 public final String image_orientation;
 public final String image_rendering;
 public final String resize;
 public final long contain_flags;
 public final double zoom;
 public final double effective_zoom;
 public final double unzoomed_font_size;
 public final String box_decoration_break;
 public final String mask_type;
 public final String forced_color_adjust;
 public final String webkit_font_smoothing;
 public final String moz_osx_font_smoothing;
 public final double text_size_adjust;
 public final int webkit_tap_highlight_color;
 public final NativeFrameSnapshot.Record svg_fill;
 public final NativeFrameSnapshot.Record svg_stroke;
 public final Length svg_stroke_width;
 public final double svg_fill_opacity;
 public final double svg_stroke_opacity;
 public final String svg_fill_rule;
 public final String svg_stroke_linecap;
 public final String svg_stroke_linejoin;
 public final double svg_stroke_miterlimit;
 public final long svg_css_specified;
 public final long z_index;
 public final boolean z_index_auto;
 public final String lang;
 public final String hyphenate_character;
 public final boolean hyphenate_character_custom;
 public final long hyphenate_limit_word;
 public final long hyphenate_limit_before;
 public final long hyphenate_limit_after;
 public final String content_visibility;
 public final Length contain_intrinsic_width;
 public final boolean contain_intrinsic_width_auto;
 public final Length contain_intrinsic_height;
 public final boolean contain_intrinsic_height_auto;
 public final String font_size_adjust_kind;
 public final String font_size_adjust_metric;
 public final double font_size_adjust_value;
 public final String unicode_bidi;
 public final String text_combine_upright;
 public NativePaintStyle(NativeFrameSnapshot.Record source, NativeFrameSnapshot.Record visual, PaintFacts facts, boolean placeholder) {
  paint_facts=Objects.requireNonNull(facts);typography=placeholder?facts.placeholder_typography:facts.typography;
  if(typography==null)throw new IllegalArgumentException("missing C typography");
  this.source=Objects.requireNonNull(source); this.visual=visual;
  accent_color=(int)integer(source,"accent_color");
  accent_color_mode=symbol(source,"accent_color_mode","LP_COLOR_MODE_AUTO","LP_COLOR_MODE_CURRENTCOLOR","LP_COLOR_MODE_COLOR");
  align_content=symbol(source,"align_content","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  align_items=symbol(source,"align_items","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  align_self=symbol(source,"align_self","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  anim_delay_ms=number(source,"anim_delay_ms");
  anim_direction=symbol(source,"anim_direction","LP_ANIM_DIR_NORMAL","LP_ANIM_DIR_REVERSE","LP_ANIM_DIR_ALTERNATE","LP_ANIM_DIR_ALT_REVERSE");
  anim_duration_ms=number(source,"anim_duration_ms");
  anim_fill=symbol(source,"anim_fill","LP_ANIM_FILL_NONE","LP_ANIM_FILL_FORWARDS","LP_ANIM_FILL_BACKWARDS","LP_ANIM_FILL_BOTH");
  anim_fill_applied=flag(source,"anim_fill_applied");
  anim_iterations=number(source,"anim_iterations");
  anim_name=(String)required(source,"anim_name");
  anim_timing=record(source,"anim_timing");
  anim_under_bg=(int)integer(source,"anim_under_bg");
  anim_under_opacity=number(source,"anim_under_opacity");
  anim_under_transform=record(source,"anim_under_transform");
  aspect_ratio=number(source,"aspect_ratio");
  aspect_ratio_from_css=flag(source,"aspect_ratio_from_css");
  author_bg=flag(source,"author_bg");
  author_color=flag(source,"author_color");
  author_paint=flag(source,"author_paint");
  backdrop_filter=record(source,"backdrop_filter");
  backface_hidden=flag(source,"backface_hidden");
  background_color=(int)integer(source,"background_color");
  bg=record(source,"bg");
  border_bottom=number(source,"border_bottom");
  border_bottom_color=(int)integer(source,"border_bottom_color");
  border_bottom_style=symbol(source,"border_bottom_style","LP_BORDER_NONE","LP_BORDER_SOLID","LP_BORDER_DASHED","LP_BORDER_DOTTED","LP_BORDER_HIDDEN","LP_BORDER_DOUBLE","LP_BORDER_GROOVE","LP_BORDER_RIDGE","LP_BORDER_INSET","LP_BORDER_OUTSET");
  border_box=flag(source,"border_box");
  border_left=number(source,"border_left");
  border_left_color=(int)integer(source,"border_left_color");
  border_left_style=symbol(source,"border_left_style","LP_BORDER_NONE","LP_BORDER_SOLID","LP_BORDER_DASHED","LP_BORDER_DOTTED","LP_BORDER_HIDDEN","LP_BORDER_DOUBLE","LP_BORDER_GROOVE","LP_BORDER_RIDGE","LP_BORDER_INSET","LP_BORDER_OUTSET");
  border_right=number(source,"border_right");
  border_right_color=(int)integer(source,"border_right_color");
  border_right_style=symbol(source,"border_right_style","LP_BORDER_NONE","LP_BORDER_SOLID","LP_BORDER_DASHED","LP_BORDER_DOTTED","LP_BORDER_HIDDEN","LP_BORDER_DOUBLE","LP_BORDER_GROOVE","LP_BORDER_RIDGE","LP_BORDER_INSET","LP_BORDER_OUTSET");
  border_top=number(source,"border_top");
  border_top_color=(int)integer(source,"border_top_color");
  border_top_style=symbol(source,"border_top_style","LP_BORDER_NONE","LP_BORDER_SOLID","LP_BORDER_DASHED","LP_BORDER_DOTTED","LP_BORDER_HIDDEN","LP_BORDER_DOUBLE","LP_BORDER_GROOVE","LP_BORDER_RIDGE","LP_BORDER_INSET","LP_BORDER_OUTSET");
  bottom=new Length(record(source,"bottom"));
  break_anywhere=flag(source,"break_anywhere");
  caret_color=(int)integer(source,"caret_color");
  caret_color_mode=symbol(source,"caret_color_mode","LP_COLOR_MODE_AUTO","LP_COLOR_MODE_CURRENTCOLOR","LP_COLOR_MODE_COLOR");
  clip_path=record(source,"clip_path");
  has_clip_path=flag(clip_path,"active");
  color=(int)integer(source,"color");
  color_scheme_flags=integer(source,"color_scheme_flags");
  color_value=record(source,"color_value");
  color_value_mirror=(int)integer(source,"color_value_mirror");
  color_value_valid=flag(source,"color_value_valid");
  column_gap=new Length(record(source,"column_gap"));
  content=(String)required(source,"content");
  cursor=symbol(source,"cursor","LP_CURSOR_AUTO","LP_CURSOR_DEFAULT","LP_CURSOR_NONE","LP_CURSOR_CONTEXT_MENU","LP_CURSOR_HELP","LP_CURSOR_POINTER","LP_CURSOR_PROGRESS","LP_CURSOR_WAIT","LP_CURSOR_CELL","LP_CURSOR_CROSSHAIR","LP_CURSOR_TEXT","LP_CURSOR_VERTICAL_TEXT","LP_CURSOR_ALIAS","LP_CURSOR_COPY","LP_CURSOR_MOVE","LP_CURSOR_NO_DROP","LP_CURSOR_NOT_ALLOWED","LP_CURSOR_GRAB","LP_CURSOR_GRABBING","LP_CURSOR_ALL_SCROLL","LP_CURSOR_COL_RESIZE","LP_CURSOR_ROW_RESIZE","LP_CURSOR_N_RESIZE","LP_CURSOR_E_RESIZE","LP_CURSOR_S_RESIZE","LP_CURSOR_W_RESIZE","LP_CURSOR_NE_RESIZE","LP_CURSOR_NW_RESIZE","LP_CURSOR_SE_RESIZE","LP_CURSOR_SW_RESIZE","LP_CURSOR_EW_RESIZE","LP_CURSOR_NS_RESIZE","LP_CURSOR_NESW_RESIZE","LP_CURSOR_NWSE_RESIZE","LP_CURSOR_ZOOM_IN","LP_CURSOR_ZOOM_OUT");
  custom=record(source,"custom");
  decorations_in_effect=integer(source,"decorations_in_effect");
  decorations_color_in_effect=(int)integer(source,"decorations_color_in_effect");
  decorations_style_in_effect=symbol(source,"decorations_style_in_effect","LP_TDS_SOLID","LP_TDS_DOUBLE","LP_TDS_DOTTED","LP_TDS_DASHED","LP_TDS_WAVY");
  decorations_thickness_kind_in_effect=symbol(source,"decorations_thickness_kind_in_effect","LP_TDT_AUTO","LP_TDT_FROM_FONT","LP_TDT_LENGTH");
  decorations_thickness_in_effect=new Length(record(source,"decorations_thickness_in_effect"));
  display=symbol(source,"display","LP_DISP_BLOCK","LP_DISP_INLINE","LP_DISP_INLINE_BLOCK","LP_DISP_FLEX","LP_DISP_INLINE_FLEX","LP_DISP_GRID","LP_DISP_INLINE_GRID","LP_DISP_NONE","LP_DISP_CONTENTS","LP_DISP_FLOW_ROOT","LP_DISP_LIST_ITEM","LP_DISP_TABLE","LP_DISP_INLINE_TABLE","LP_DISP_TABLE_ROW_GROUP","LP_DISP_TABLE_HEADER_GROUP","LP_DISP_TABLE_FOOTER_GROUP","LP_DISP_TABLE_ROW","LP_DISP_TABLE_COLUMN_GROUP","LP_DISP_TABLE_COLUMN","LP_DISP_TABLE_CELL","LP_DISP_TABLE_CAPTION","LP_DISP_RUBY","LP_DISP_BLOCK_RUBY","LP_DISP_RUBY_BASE","LP_DISP_RUBY_TEXT","LP_DISP_RUBY_BASE_CONTAINER","LP_DISP_RUBY_TEXT_CONTAINER");
  field_sizing=symbol(source,"field_sizing","LP_FIELD_SIZING_FIXED","LP_FIELD_SIZING_CONTENT");
  filter=record(source,"filter");
  flex_basis=new Length(record(source,"flex_basis"));
  flex_direction=symbol(source,"flex_direction","LP_FLEX_ROW","LP_FLEX_ROW_REVERSE","LP_FLEX_COLUMN","LP_FLEX_COLUMN_REVERSE");
  flex_grow=number(source,"flex_grow");
  flex_shrink=number(source,"flex_shrink");
  flex_wrap=flag(source,"flex_wrap");
  font_family=(String)required(source,"font_family");
  font_size=number(source,"font_size");
  font_weight=integer(source,"font_weight");
  grid_area=(String)required(source,"grid_area");
  grid_area_count=integer(source,"grid_area_count");
  grid_areas=(List<?>)required(source,"grid_areas");
  grid_auto_cols=record(source,"grid_auto_cols");
  grid_auto_flow_column=flag(source,"grid_auto_flow_column");
  grid_auto_flow_dense=flag(source,"grid_auto_flow_dense");
  grid_auto_rows=record(source,"grid_auto_rows");
  grid_col_end=integer(source,"grid_col_end");
  grid_col_span=integer(source,"grid_col_span");
  grid_col_start=integer(source,"grid_col_start");
  grid_cols=record(source,"grid_cols");
  grid_row_end=integer(source,"grid_row_end");
  grid_row_span=integer(source,"grid_row_span");
  grid_row_start=integer(source,"grid_row_start");
  grid_rows=record(source,"grid_rows");
  has_backdrop_filter=integer(backdrop_filter,"count")>0;
  has_column_gap=flag(source,"has_column_gap");
  has_filter=integer(filter,"count")>0;
  has_gradient=flag(source,"has_gradient");
  has_grid_auto_cols=flag(source,"has_grid_auto_cols");
  has_grid_auto_rows=flag(source,"has_grid_auto_rows");
  mask=record(source,"mask");
  has_mask=flag(mask,"active");
  has_perspective=flag(source,"has_perspective");
  has_row_gap=flag(source,"has_row_gap");
  height=new Length(record(source,"height"));
  individual_transform=(List<?>)required(source,"individual_transform");
  individual_transform_set=(List<?>)required(source,"individual_transform_set");
  isolation_isolate=flag(source,"isolation_isolate");
  italic=flag(source,"italic");
  justify_content=symbol(source,"justify_content","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  justify_items=symbol(source,"justify_items","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  justify_self=symbol(source,"justify_self","LP_ALIGN_AUTO","LP_ALIGN_FLEX_START","LP_ALIGN_CENTER","LP_ALIGN_FLEX_END","LP_ALIGN_SPACE_BETWEEN","LP_ALIGN_SPACE_AROUND","LP_ALIGN_SPACE_EVENLY","LP_ALIGN_STRETCH","LP_ALIGN_BASELINE","LP_ALIGN_NORMAL");
  left=new Length(record(source,"left"));
  letter_spacing=number(source,"letter_spacing");
  line_clamp=integer(source,"line_clamp");
  line_height=number(source,"line_height");
  line_height_kind=symbol(source,"line_height_kind","LP_LH_NORMAL","LP_LH_NUMBER","LP_LH_PX");
  margin_bottom=new Length(record(source,"margin_bottom"));
  margin_left=new Length(record(source,"margin_left"));
  margin_right=new Length(record(source,"margin_right"));
  margin_top=new Length(record(source,"margin_top"));
  max_height=new Length(record(source,"max_height"));
  max_width=new Length(record(source,"max_width"));
  min_height=new Length(record(source,"min_height"));
  min_width=new Length(record(source,"min_width"));
  mix_blend_mode=symbol(source,"mix_blend_mode","LP_BLEND_NORMAL","LP_BLEND_MULTIPLY","LP_BLEND_SCREEN","LP_BLEND_OVERLAY","LP_BLEND_DARKEN","LP_BLEND_LIGHTEN","LP_BLEND_COLOR_DODGE","LP_BLEND_COLOR_BURN","LP_BLEND_HARD_LIGHT","LP_BLEND_SOFT_LIGHT","LP_BLEND_DIFFERENCE","LP_BLEND_EXCLUSION","LP_BLEND_HUE","LP_BLEND_SATURATION","LP_BLEND_COLOR","LP_BLEND_LUMINOSITY","LP_BLEND_PLUS_DARKER","LP_BLEND_PLUS_LIGHTER");
  has_mix_blend_mode=!"LP_BLEND_NORMAL".equals(mix_blend_mode);
  object_fit=symbol(source,"object_fit","LP_OBJ_FIT_FILL","LP_OBJ_FIT_CONTAIN","LP_OBJ_FIT_COVER","LP_OBJ_FIT_NONE","LP_OBJ_FIT_SCALE_DOWN");
  object_fit_set=flag(source,"object_fit_set");
  object_position=record(source,"object_position");
  opacity=number(source,"opacity");
  order=integer(source,"order");
  outline_color=(int)integer(source,"outline_color");
  outline_offset=number(source,"outline_offset");
  outline_style=symbol(source,"outline_style","LP_OUTLINE_NONE","LP_OUTLINE_AUTO","LP_OUTLINE_SOLID","LP_OUTLINE_DASHED","LP_OUTLINE_DOTTED","LP_OUTLINE_DOUBLE","LP_OUTLINE_GROOVE","LP_OUTLINE_RIDGE","LP_OUTLINE_INSET","LP_OUTLINE_OUTSET");
  outline_width=number(source,"outline_width");
  overflow_wrap_anywhere=flag(source,"overflow_wrap_anywhere");
  overflow_x=symbol(source,"overflow_x","LP_OVERFLOW_VISIBLE","LP_OVERFLOW_HIDDEN","LP_OVERFLOW_AUTO","LP_OVERFLOW_SCROLL","LP_OVERFLOW_CLIP");
  overflow_y=symbol(source,"overflow_y","LP_OVERFLOW_VISIBLE","LP_OVERFLOW_HIDDEN","LP_OVERFLOW_AUTO","LP_OVERFLOW_SCROLL","LP_OVERFLOW_CLIP");
  padding_bottom=new Length(record(source,"padding_bottom"));
  padding_left=new Length(record(source,"padding_left"));
  padding_right=new Length(record(source,"padding_right"));
  padding_top=new Length(record(source,"padding_top"));
  perspective=number(source,"perspective");
  perspective_origin_x=new Length(record(source,"perspective_origin_x"));
  perspective_origin_y=new Length(record(source,"perspective_origin_y"));
  pointer_events_none=flag(source,"pointer_events_none");
  position=symbol(source,"position","LP_POS_STATIC","LP_POS_RELATIVE","LP_POS_ABSOLUTE","LP_POS_FIXED","LP_POS_STICKY");
  precise_gradient=(NativeFrameSnapshot.GradientRef)required(source,"precise_gradient");
  preserve_3d=flag(source,"preserve_3d");
  List<Length> corners=new ArrayList<>();for(Object r:(List<?>)required(source,"radii"))corners.add(new Length((NativeFrameSnapshot.Record)r));radii=Collections.unmodifiableList(corners);
  right=new Length(record(source,"right"));
  root_ch_px=number(source,"root_ch_px");
  root_font_size=number(source,"root_font_size");
  row_gap=new Length(record(source,"row_gap"));
  shadow_count=integer(source,"shadow_count");
  shadows=(List<?>)required(source,"shadows");
  tab_size=number(source,"tab_size");
  tab_size_is_length=flag(source,"tab_size_is_length");
  tag_kind=integer(source,"tag_kind");
  text_align=symbol(source,"text_align","LP_TA_START","LP_TA_LEFT","LP_TA_CENTER","LP_TA_RIGHT","LP_TA_END","LP_TA_JUSTIFY");
  text_align_last=symbol(source,"text_align_last","LP_TAL_AUTO","LP_TAL_START","LP_TAL_END","LP_TAL_LEFT","LP_TAL_RIGHT","LP_TAL_CENTER","LP_TAL_JUSTIFY");
  text_decoration=integer(source,"text_decoration");
  text_decoration_color=(int)integer(source,"text_decoration_color");
  text_decoration_color_is_current=flag(source,"text_decoration_color_is_current");
  text_decoration_skip_ink=symbol(source,"text_decoration_skip_ink","LP_TDSI_AUTO","LP_TDSI_NONE","LP_TDSI_ALL");
  text_decoration_style=symbol(source,"text_decoration_style","LP_TDS_SOLID","LP_TDS_DOUBLE","LP_TDS_DOTTED","LP_TDS_DASHED","LP_TDS_WAVY");
  text_decoration_thickness_kind=symbol(source,"text_decoration_thickness_kind","LP_TDT_AUTO","LP_TDT_FROM_FONT","LP_TDT_LENGTH");
  text_decoration_thickness=new Length(record(source,"text_decoration_thickness"));
  text_emphasis_color=(int)integer(source,"text_emphasis_color");
  text_emphasis_color_is_current=flag(source,"text_emphasis_color_is_current");
  text_emphasis_open=flag(source,"text_emphasis_open");
  text_emphasis_position=integer(source,"text_emphasis_position");
  text_emphasis_shape=symbol(source,"text_emphasis_shape","LP_TE_SHAPE_NONE","LP_TE_SHAPE_DOT","LP_TE_SHAPE_CIRCLE","LP_TE_SHAPE_DOUBLE_CIRCLE","LP_TE_SHAPE_TRIANGLE","LP_TE_SHAPE_SESAME","LP_TE_SHAPE_STRING","LP_TE_SHAPE_AUTO");
  Object emStrObj=source.get("text_emphasis_str");
  text_emphasis_str=emStrObj instanceof String ? (String)emStrObj : "";
  text_indent=new Length(record(source,"text_indent"));
  text_overflow_ellipsis=flag(source,"text_overflow_ellipsis");
  text_shadow_count=integer(source,"text_shadow_count");
  text_shadows=(List<?>)required(source,"text_shadows");
  text_transform=symbol(source,"text_transform","LP_TT_NONE","LP_TT_UPPERCASE","LP_TT_LOWERCASE","LP_TT_CAPITALIZE");
  text_underline_offset_auto=flag(source,"text_underline_offset_auto");
  text_underline_offset=new Length(record(source,"text_underline_offset"));
  text_underline_position=integer(source,"text_underline_position");
  top=new Length(record(source,"top"));
  transform=record(source,"transform");
  transform_box=symbol(source,"transform_box","LP_TRANSFORM_BOX_VIEW","LP_TRANSFORM_BOX_BORDER","LP_TRANSFORM_BOX_CONTENT","LP_TRANSFORM_BOX_FILL","LP_TRANSFORM_BOX_STROKE");
  transform_list=record(source,"transform_list");
  transform_origin_x=new Length(record(source,"transform_origin_x"));
  transform_origin_y=new Length(record(source,"transform_origin_y"));
  transform_origin_z=number(source,"transform_origin_z");
  transitions=record(source,"transitions");
  user_select=symbol(source,"user_select","LP_USER_SELECT_AUTO","LP_USER_SELECT_NONE","LP_USER_SELECT_TEXT","LP_USER_SELECT_ALL","LP_USER_SELECT_CONTAIN");
  vertical_align=symbol(source,"vertical_align","LP_VA_BASELINE","LP_VA_SUB","LP_VA_SUPER","LP_VA_TEXT_TOP","LP_VA_TEXT_BOTTOM","LP_VA_MIDDLE","LP_VA_TOP","LP_VA_BOTTOM","LP_VA_LENGTH");
  vertical_align_len=new Length(record(source,"vertical_align_len"));
  visible=flag(source,"visible");
  white_space=symbol(source,"white_space","LP_WS_NORMAL","LP_WS_NOWRAP","LP_WS_PRE","LP_WS_PRE_WRAP","LP_WS_PRE_LINE");
  white_space_collapse=symbol(source,"white_space_collapse","LP_WSC_COLLAPSE","LP_WSC_PRESERVE","LP_WSC_PRESERVE_BREAKS","LP_WSC_PRESERVE_SPACES","LP_WSC_BREAK_SPACES","LP_WSC_DISCARD");
  width=new Length(record(source,"width"));
  will_change_flags=integer(source,"will_change_flags");
  word_break_anywhere=flag(source,"word_break_anywhere");
  word_spacing=number(source,"word_spacing");
  direction_rtl=flag(source,"direction_rtl");
  writing_mode=symbol(source,"writing_mode","LP_WM_HORIZONTAL_TB","LP_WM_VERTICAL_RL","LP_WM_VERTICAL_LR","LP_WM_SIDEWAYS_RL","LP_WM_SIDEWAYS_LR");
  text_orientation=symbol(source,"text_orientation","LP_TEXT_ORIENT_MIXED","LP_TEXT_ORIENT_UPRIGHT","LP_TEXT_ORIENT_SIDEWAYS");
  overscroll_behavior_x=symbol(source,"overscroll_behavior_x","LP_OVERSCROLL_AUTO","LP_OVERSCROLL_CONTAIN","LP_OVERSCROLL_NONE");
  overscroll_behavior_y=symbol(source,"overscroll_behavior_y","LP_OVERSCROLL_AUTO","LP_OVERSCROLL_CONTAIN","LP_OVERSCROLL_NONE");
  scroll_behavior=symbol(source,"scroll_behavior","LP_SCROLL_BEHAVIOR_AUTO","LP_SCROLL_BEHAVIOR_SMOOTH");
  scroll_margin_bottom=number(source,"scroll_margin_bottom");
  scroll_margin_left=number(source,"scroll_margin_left");
  scroll_margin_right=number(source,"scroll_margin_right");
  scroll_margin_top=number(source,"scroll_margin_top");
  scroll_padding_bottom=new Length(record(source,"scroll_padding_bottom"));
  scroll_padding_left=new Length(record(source,"scroll_padding_left"));
  scroll_padding_right=new Length(record(source,"scroll_padding_right"));
  scroll_padding_top=new Length(record(source,"scroll_padding_top"));
  scroll_snap_align_x=symbol(source,"scroll_snap_align_x","LP_SCROLL_SNAP_ALIGN_NONE","LP_SCROLL_SNAP_ALIGN_START","LP_SCROLL_SNAP_ALIGN_END","LP_SCROLL_SNAP_ALIGN_CENTER");
  scroll_snap_align_y=symbol(source,"scroll_snap_align_y","LP_SCROLL_SNAP_ALIGN_NONE","LP_SCROLL_SNAP_ALIGN_START","LP_SCROLL_SNAP_ALIGN_END","LP_SCROLL_SNAP_ALIGN_CENTER");
  scroll_snap_axis=symbol(source,"scroll_snap_axis","LP_SCROLL_SNAP_NONE","LP_SCROLL_SNAP_X","LP_SCROLL_SNAP_Y","LP_SCROLL_SNAP_BOTH");
  scroll_snap_stop=symbol(source,"scroll_snap_stop","LP_SCROLL_SNAP_STOP_NORMAL","LP_SCROLL_SNAP_STOP_ALWAYS");
  scroll_snap_strictness=symbol(source,"scroll_snap_strictness","LP_SCROLL_SNAP_PROXIMITY","LP_SCROLL_SNAP_MANDATORY");
  scrollbar_color_flags=integer(source,"scrollbar_color_flags");
  scrollbar_gutter=symbol(source,"scrollbar_gutter","LP_SCROLLBAR_GUTTER_AUTO","LP_SCROLLBAR_GUTTER_STABLE","LP_SCROLLBAR_GUTTER_STABLE_BOTH");
  scrollbar_thumb_color=(int)integer(source,"scrollbar_thumb_color");
  scrollbar_track_color=(int)integer(source,"scrollbar_track_color");
  scrollbar_width=symbol(source,"scrollbar_width","LP_SCROLLBAR_WIDTH_AUTO","LP_SCROLLBAR_WIDTH_THIN","LP_SCROLLBAR_WIDTH_NONE");
  appearance=symbol(source,"appearance","LP_APPEARANCE_AUTO","LP_APPEARANCE_NONE","LP_APPEARANCE_BUTTON","LP_APPEARANCE_TEXTFIELD","LP_APPEARANCE_MENULIST","LP_APPEARANCE_MENULIST_BUTTON","LP_APPEARANCE_SEARCHFIELD","LP_APPEARANCE_TEXTAREA","LP_APPEARANCE_CHECKBOX","LP_APPEARANCE_RADIO","LP_APPEARANCE_LISTBOX","LP_APPEARANCE_METER","LP_APPEARANCE_PROGRESS_BAR","LP_APPEARANCE_SLIDER_HORIZONTAL","LP_APPEARANCE_SQUARE_BUTTON","LP_APPEARANCE_PUSH_BUTTON","LP_APPEARANCE_COMPAT_AUTO");
  break_after=symbol(source,"break_after","LP_BREAK_AUTO","LP_BREAK_AVOID","LP_BREAK_ALL","LP_BREAK_AVOID_PAGE","LP_BREAK_PAGE","LP_BREAK_LEFT","LP_BREAK_RIGHT","LP_BREAK_RECTO","LP_BREAK_VERSO","LP_BREAK_AVOID_COLUMN","LP_BREAK_COLUMN","LP_BREAK_AVOID_REGION","LP_BREAK_REGION");
  break_before=symbol(source,"break_before","LP_BREAK_AUTO","LP_BREAK_AVOID","LP_BREAK_ALL","LP_BREAK_AVOID_PAGE","LP_BREAK_PAGE","LP_BREAK_LEFT","LP_BREAK_RIGHT","LP_BREAK_RECTO","LP_BREAK_VERSO","LP_BREAK_AVOID_COLUMN","LP_BREAK_COLUMN","LP_BREAK_AVOID_REGION","LP_BREAK_REGION");
  break_inside=symbol(source,"break_inside","LP_BREAK_INSIDE_AUTO","LP_BREAK_INSIDE_AVOID","LP_BREAK_INSIDE_AVOID_PAGE","LP_BREAK_INSIDE_AVOID_COLUMN","LP_BREAK_INSIDE_AVOID_REGION");
  column_count=integer(source,"column_count");
  column_fill=symbol(source,"column_fill","LP_COL_FILL_BALANCE","LP_COL_FILL_AUTO");
  column_rule_color=(int)integer(source,"column_rule_color");
  column_rule_color_is_current=flag(source,"column_rule_color_is_current");
  column_rule_style=symbol(source,"column_rule_style","LP_BORDER_NONE","LP_BORDER_SOLID","LP_BORDER_DASHED","LP_BORDER_DOTTED","LP_BORDER_HIDDEN","LP_BORDER_DOUBLE","LP_BORDER_GROOVE","LP_BORDER_RIDGE","LP_BORDER_INSET","LP_BORDER_OUTSET");
  column_rule_width=number(source,"column_rule_width");
  column_span=symbol(source,"column_span","LP_COL_SPAN_NONE","LP_COL_SPAN_ALL");
  column_width=new Length(record(source,"column_width"));
  css_clear=symbol(source,"css_clear","LP_CLEAR_NONE","LP_CLEAR_LEFT","LP_CLEAR_RIGHT","LP_CLEAR_BOTH","LP_CLEAR_INLINE_START","LP_CLEAR_INLINE_END");
  css_float=symbol(source,"css_float","LP_FLOAT_NONE","LP_FLOAT_LEFT","LP_FLOAT_RIGHT","LP_FLOAT_INLINE_START","LP_FLOAT_INLINE_END");
  font_feature_count=integer(source,"font_feature_count");
  font_features=(List<?>)required(source,"font_features");
  font_kerning=symbol(source,"font_kerning","LP_FKERN_AUTO","LP_FKERN_NORMAL","LP_FKERN_NONE");
  font_optical_sizing=symbol(source,"font_optical_sizing","LP_FOS_AUTO","LP_FOS_NONE");
  font_stretch=number(source,"font_stretch");
  font_synthesis_small_caps=symbol(source,"font_synthesis_small_caps","LP_FSYN_AUTO","LP_FSYN_NONE");
  font_synthesis_style=symbol(source,"font_synthesis_style","LP_FSYN_AUTO","LP_FSYN_NONE");
  font_synthesis_weight=symbol(source,"font_synthesis_weight","LP_FSYN_AUTO","LP_FSYN_NONE");
  font_variant_caps=symbol(source,"font_variant_caps","LP_FVC_NORMAL","LP_FVC_SMALL_CAPS","LP_FVC_ALL_SMALL_CAPS","LP_FVC_PETITE_CAPS","LP_FVC_ALL_PETITE_CAPS","LP_FVC_UNICASE","LP_FVC_TITLING_CAPS");
  font_variant_east_asian=integer(source,"font_variant_east_asian");
  font_variant_alternates=(String)required(source,"font_variant_alternates");
  font_alt_feature_count=integer(source,"font_alt_feature_count");
  font_alt_features=(List<?>)required(source,"font_alt_features");
  font_palette=(String)required(source,"font_palette");
  font_palette_spec=(NativeFrameSnapshot.Record)required(source,"font_palette_spec");
  font_variant_ligatures=integer(source,"font_variant_ligatures");
  font_variant_numeric=integer(source,"font_variant_numeric");
  font_variant_position=symbol(source,"font_variant_position","LP_FVP_NORMAL","LP_FVP_SUB","LP_FVP_SUPER");
  font_variation_count=integer(source,"font_variation_count");
  font_variations=(List<?>)required(source,"font_variations");
  hyphens=symbol(source,"hyphens","LP_HYPHENS_NONE","LP_HYPHENS_MANUAL","LP_HYPHENS_AUTO");
  line_break=symbol(source,"line_break","LP_LINE_BREAK_AUTO","LP_LINE_BREAK_LOOSE","LP_LINE_BREAK_NORMAL","LP_LINE_BREAK_STRICT","LP_LINE_BREAK_ANYWHERE");
  image_orientation=symbol(source,"image_orientation","LP_IO_FROM_IMAGE","LP_IO_NONE");
  image_rendering=symbol(source,"image_rendering","LP_IR_AUTO","LP_IR_CRISP_EDGES","LP_IR_PIXELATED");
  resize=symbol(source,"resize","LP_RESIZE_NONE","LP_RESIZE_BOTH","LP_RESIZE_HORIZONTAL","LP_RESIZE_VERTICAL","LP_RESIZE_BLOCK","LP_RESIZE_INLINE");
  contain_flags=integer(source,"contain_flags");
  zoom=number(source,"zoom");
  effective_zoom=number(source,"effective_zoom");
  unzoomed_font_size=number(source,"unzoomed_font_size");
  box_decoration_break=symbol(source,"box_decoration_break","LP_BOX_DEC_SLICE","LP_BOX_DEC_CLONE");
  mask_type=symbol(source,"mask_type","LP_MASK_TYPE_LUMINANCE","LP_MASK_TYPE_ALPHA");
  forced_color_adjust=symbol(source,"forced_color_adjust","LP_FORCED_COLOR_AUTO","LP_FORCED_COLOR_NONE","LP_FORCED_COLOR_PRESERVE_PARENT_COLOR");
  webkit_font_smoothing=symbol(source,"webkit_font_smoothing","LP_FONT_SMOOTH_AUTO","LP_FONT_SMOOTH_ANTIALIASED","LP_FONT_SMOOTH_NONE","LP_FONT_SMOOTH_SUBPIXEL_ANTIALIASED");
  moz_osx_font_smoothing=symbol(source,"moz_osx_font_smoothing","LP_MOZ_FONT_SMOOTH_AUTO","LP_MOZ_FONT_SMOOTH_GRAYSCALE");
  text_size_adjust=number(source,"text_size_adjust");
  webkit_tap_highlight_color=(int)integer(source,"webkit_tap_highlight_color");
  svg_fill=record(source,"svg_fill");
  svg_stroke=record(source,"svg_stroke");
  svg_stroke_width=new Length(record(source,"svg_stroke_width"));
  svg_fill_opacity=number(source,"svg_fill_opacity");
  svg_stroke_opacity=number(source,"svg_stroke_opacity");
  svg_fill_rule=symbol(source,"svg_fill_rule","LP_SVG_FILL_RULE_NONZERO","LP_SVG_FILL_RULE_EVENODD");
  svg_stroke_linecap=symbol(source,"svg_stroke_linecap","LP_SVG_LINECAP_BUTT","LP_SVG_LINECAP_ROUND","LP_SVG_LINECAP_SQUARE");
  svg_stroke_linejoin=symbol(source,"svg_stroke_linejoin","LP_SVG_LINEJOIN_MITER","LP_SVG_LINEJOIN_ROUND","LP_SVG_LINEJOIN_BEVEL");
  svg_stroke_miterlimit=number(source,"svg_stroke_miterlimit");
  svg_css_specified=integer(source,"svg_css_specified");
  z_index=integer(source,"z_index");
  z_index_auto=flag(source,"z_index_auto");
  Object langObj=required(source,"lang");
  lang=(langObj instanceof String)?(String)langObj:"";
  Object hcObj=required(source,"hyphenate_character");
  hyphenate_character=(hcObj instanceof String)?(String)hcObj:"";
  hyphenate_character_custom=flag(source,"hyphenate_character_custom");
  hyphenate_limit_word=integer(source,"hyphenate_limit_word");
  hyphenate_limit_before=integer(source,"hyphenate_limit_before");
  hyphenate_limit_after=integer(source,"hyphenate_limit_after");
  content_visibility=symbol(source,"content_visibility","LP_CONTENT_VIS_VISIBLE","LP_CONTENT_VIS_AUTO","LP_CONTENT_VIS_HIDDEN");
  contain_intrinsic_width=new Length(record(source,"contain_intrinsic_width"));
  contain_intrinsic_width_auto=flag(source,"contain_intrinsic_width_auto");
  contain_intrinsic_height=new Length(record(source,"contain_intrinsic_height"));
  contain_intrinsic_height_auto=flag(source,"contain_intrinsic_height_auto");
  font_size_adjust_kind=symbol(source,"font_size_adjust_kind","LP_FSA_NONE","LP_FSA_NUMBER","LP_FSA_FROM_FONT");
  font_size_adjust_metric=symbol(source,"font_size_adjust_metric","LP_FSA_METRIC_EX_HEIGHT","LP_FSA_METRIC_CAP_HEIGHT","LP_FSA_METRIC_CH_WIDTH","LP_FSA_METRIC_IC_WIDTH","LP_FSA_METRIC_IC_HEIGHT");
  font_size_adjust_value=number(source,"font_size_adjust_value");
  unicode_bidi=symbol(source,"unicode_bidi","LP_UBIDI_NORMAL","LP_UBIDI_EMBED","LP_UBIDI_ISOLATE","LP_UBIDI_BIDI_OVERRIDE","LP_UBIDI_ISOLATE_OVERRIDE","LP_UBIDI_PLAINTEXT");
  text_combine_upright=symbol(source,"text_combine_upright","LP_TCU_NONE","LP_TCU_ALL");
 }
 public long effectiveContainFlags() {
  long c = contain_flags;
  if ("LP_CONTENT_VIS_HIDDEN".equals(content_visibility)) c |= 29L; /* LP_CONTAIN_STRICT */
  else if ("LP_CONTENT_VIS_AUTO".equals(content_visibility)) c |= 28L; /* LP_CONTAIN_CONTENT */
  return c;
 }
 public float computeFontSizeAdjustScale(android.graphics.Paint paint, float basePx) {
  if (!"LP_FSA_NUMBER".equals(font_size_adjust_kind) || !(font_size_adjust_value > 0.0) || !(basePx > 0.0f) || paint == null) return 1.0f;
  float actual = 0.0f;
  android.graphics.Rect bounds = new android.graphics.Rect();
  if ("LP_FSA_METRIC_CAP_HEIGHT".equals(font_size_adjust_metric)) {
   paint.getTextBounds("H", 0, 1, bounds);
   actual = bounds.height() / basePx;
  } else if ("LP_FSA_METRIC_CH_WIDTH".equals(font_size_adjust_metric)) {
   actual = paint.measureText("0") / basePx;
  } else if ("LP_FSA_METRIC_IC_WIDTH".equals(font_size_adjust_metric)) {
   actual = paint.measureText("\u6C34") / basePx;
  } else if ("LP_FSA_METRIC_IC_HEIGHT".equals(font_size_adjust_metric)) {
   paint.getTextBounds("\u6C34", 0, 1, bounds);
   actual = bounds.height() / basePx;
  } else {
   paint.getTextBounds("x", 0, 1, bounds);
   actual = bounds.height() / basePx;
  }
  if (!(actual > 0.01f) || !Float.isFinite(actual)) return 1.0f;
  float scale = (float)(font_size_adjust_value / actual);
  if (!Float.isFinite(scale) || scale <= 0.0f) return 1.0f;
  return Math.max(0.05f, Math.min(20.0f, scale));
 }
 public float resolveSvgStrokeWidth(float[] viewBox) {
  if (!"LP_LEN_VALUE".equals(svg_stroke_width.kind)) return 1.0f;
  double diag = 0.0;
  if (viewBox != null && viewBox.length >= 4 && viewBox[2] > 0f && viewBox[3] > 0f) {
   diag = Math.hypot(viewBox[2], viewBox[3]) / 1.4142135623730951;
  }
  double v = svg_stroke_width.px + svg_stroke_width.pct * diag;
  if (!Double.isFinite(v) || v < 0.0) return 0.0f;
  return (float) v;
 }
 public boolean imagePixelated() {
  return "LP_IR_PIXELATED".equals(image_rendering) || "LP_IR_CRISP_EDGES".equals(image_rendering);
 }
 public boolean imageApplyExif() {
  return !"LP_IO_NONE".equals(image_orientation);
 }
 public boolean allowsSyntheticWeight() {
  return !"LP_FSYN_NONE".equals(font_synthesis_weight);
 }
 public boolean allowsSyntheticStyle() {
  return !"LP_FSYN_NONE".equals(font_synthesis_style);
 }
 public boolean allowsSyntheticSmallCaps() {
  return !"LP_FSYN_NONE".equals(font_synthesis_small_caps);
 }
 public String formattedFontFeatures() {
  boolean hasCaps=!"LP_FVC_NORMAL".equals(font_variant_caps);
  boolean hasPos=!"LP_FVP_NORMAL".equals(font_variant_position);
  boolean hasKern=!"LP_FKERN_AUTO".equals(font_kerning);
  if(font_variant_ligatures==0L && !hasCaps && font_variant_numeric==0L && font_variant_east_asian==0L && font_alt_feature_count<=0L && !hasPos && !hasKern && font_feature_count<=0L)return null;
  Map<String,Long> merged=new LinkedHashMap<>();
  long lig=font_variant_ligatures;
  if((lig&0x001L)!=0L){merged.put("liga",0L);merged.put("clig",0L);merged.put("dlig",0L);merged.put("hlig",0L);merged.put("calt",0L);}
  else{
   if((lig&0x002L)!=0L){merged.put("liga",1L);merged.put("clig",1L);}
   if((lig&0x004L)!=0L){merged.put("liga",0L);merged.put("clig",0L);}
   if((lig&0x008L)!=0L)merged.put("dlig",1L);
   if((lig&0x010L)!=0L)merged.put("dlig",0L);
   if((lig&0x020L)!=0L)merged.put("hlig",1L);
   if((lig&0x040L)!=0L)merged.put("hlig",0L);
   if((lig&0x080L)!=0L)merged.put("calt",1L);
   if((lig&0x100L)!=0L)merged.put("calt",0L);
  }
  if("LP_FVC_SMALL_CAPS".equals(font_variant_caps)){merged.put("smcp",1L);}
  else if("LP_FVC_ALL_SMALL_CAPS".equals(font_variant_caps)){merged.put("c2sc",1L);merged.put("smcp",1L);}
  else if("LP_FVC_PETITE_CAPS".equals(font_variant_caps)){merged.put("pcap",1L);}
  else if("LP_FVC_ALL_PETITE_CAPS".equals(font_variant_caps)){merged.put("c2pc",1L);merged.put("pcap",1L);}
  else if("LP_FVC_UNICASE".equals(font_variant_caps)){merged.put("unic",1L);}
  else if("LP_FVC_TITLING_CAPS".equals(font_variant_caps)){merged.put("titl",1L);}
  long f=font_variant_numeric;
  if((f&0x01L)!=0L)merged.put("lnum",1L);
  if((f&0x02L)!=0L)merged.put("onum",1L);
  if((f&0x04L)!=0L)merged.put("pnum",1L);
  if((f&0x08L)!=0L)merged.put("tnum",1L);
  if((f&0x10L)!=0L)merged.put("frac",1L);
  if((f&0x20L)!=0L)merged.put("afrc",1L);
  if((f&0x40L)!=0L)merged.put("ordn",1L);
  if((f&0x80L)!=0L)merged.put("zero",1L);
  long ea=font_variant_east_asian;
  if((ea&0x001L)!=0L)merged.put("jp78",1L);
  if((ea&0x002L)!=0L)merged.put("jp83",1L);
  if((ea&0x004L)!=0L)merged.put("jp90",1L);
  if((ea&0x008L)!=0L)merged.put("jp04",1L);
  if((ea&0x010L)!=0L)merged.put("smpl",1L);
  if((ea&0x020L)!=0L)merged.put("trad",1L);
  if((ea&0x040L)!=0L)merged.put("fwid",1L);
  if((ea&0x080L)!=0L)merged.put("pwid",1L);
  if((ea&0x100L)!=0L)merged.put("ruby",1L);
  if(font_alt_feature_count>0L && font_alt_features!=null){
   int acnt=(int)Math.min(font_alt_feature_count,font_alt_features.size());
   for(int i=0;i<acnt;i++){
    NativeFrameSnapshot.Record r=(NativeFrameSnapshot.Record)font_alt_features.get(i);
    String tag=(String)required(r,"tag");
    if(tag!=null&&tag.length()==4)merged.put(tag,integer(r,"value"));
   }
  }
  if("LP_FVP_SUB".equals(font_variant_position))merged.put("subs",1L);
  else if("LP_FVP_SUPER".equals(font_variant_position))merged.put("sups",1L);
  if("LP_FKERN_NONE".equals(font_kerning))merged.put("kern",0L);
  else if("LP_FKERN_NORMAL".equals(font_kerning))merged.put("kern",1L);
  int cnt=(int)Math.min(font_feature_count,font_features.size());
  for(int i=0;i<cnt;i++){
   NativeFrameSnapshot.Record r=(NativeFrameSnapshot.Record)font_features.get(i);
   String tag=(String)required(r,"tag");
   if(tag!=null&&tag.length()==4)merged.put(tag,integer(r,"value"));
  }
  if(merged.isEmpty())return null;
  StringBuilder sb=new StringBuilder();
  for(Map.Entry<String,Long> e:merged.entrySet()){
   if(sb.length()>0)sb.append(", ");
   sb.append('"').append(e.getKey()).append("\" ").append(e.getValue());
  }
  return sb.toString();
 }
 public String formattedFontVariations() {
  boolean hasStretch=Double.isFinite(font_stretch)&&Math.abs(font_stretch-100.0)>0.01;
  if(!hasStretch && font_variation_count<=0L)return null;
  Map<String,Double> merged=new LinkedHashMap<>();
  if(hasStretch)merged.put("wdth",font_stretch);
  int cnt=(int)Math.min(font_variation_count,font_variations.size());
  for(int i=0;i<cnt;i++){
   NativeFrameSnapshot.Record r=(NativeFrameSnapshot.Record)font_variations.get(i);
   String tag=(String)required(r,"tag");
   if(tag!=null&&tag.length()==4)merged.put(tag,number(r,"value"));
  }
  if(merged.isEmpty())return null;
  StringBuilder sb=new StringBuilder();
  for(Map.Entry<String,Double> e:merged.entrySet()){
   if(sb.length()>0)sb.append(", ");
   sb.append('\'').append(e.getKey()).append("' ").append(String.format(Locale.US,"%.4g",e.getValue()));
  }
  return sb.toString();
 }
 public boolean hidesScrollbars() { return "LP_SCROLLBAR_WIDTH_NONE".equals(scrollbar_width); }
 public boolean hasStyledScrollbars() {
  if (hidesScrollbars()) return false;
  return (scrollbar_color_flags & 1L) != 0L
      || "LP_SCROLLBAR_WIDTH_THIN".equals(scrollbar_width)
      || !"LP_SCROLLBAR_GUTTER_AUTO".equals(scrollbar_gutter);
 }
 public static final class Length {
  public final NativeFrameSnapshot.Record source;
  public final String kind;
  public final double px,pct;
  Length(NativeFrameSnapshot.Record r) { source=r; kind=symbol(r,"kind","LP_LEN_AUTO","LP_LEN_NONE","LP_LEN_MIN_CONTENT","LP_LEN_MAX_CONTENT","LP_LEN_FIT_CONTENT","LP_LEN_VALUE","LP_LEN_CLAMP");px=number(r,"px");pct=number(r,"pct"); }
 }
 /** Atomic final visual supplied by C, including FLIP. Placeholder has no independent visual. */
 public NativeFrameSnapshot.Record finalVisual() {if(visual==null)throw new IllegalStateException("placeholder has no final visual");return visual;}
 public double finalNumber(String field) { if(visual==null)throw new IllegalStateException("no final visual for placeholder slot");return number(visual,field); }
 public enum BorderEdge { TOP, RIGHT, BOTTOM, LEFT }
 public int finalBorderColor(BorderEdge edge) {
  if(visual==null)throw new IllegalStateException("no final visual for placeholder slot");
  List<?> colors=(List<?>)required(visual,"border_colors");
  if(colors.size()!=4)throw new IllegalArgumentException("invalid C border colors");
  return (int)((Number)colors.get(Objects.requireNonNull(edge).ordinal())).longValue();
 }
 public String finalBorderStyle(BorderEdge edge) {
  if(visual==null)return borderStyleForEdge(edge);
  long mask=integer(visual,"mask");
  int idx=Objects.requireNonNull(edge).ordinal();
  if((mask & (1024L << idx))==0L)return borderStyleForEdge(edge);
  List<?> styles=(List<?>)required(visual,"border_styles");
  if(styles.size()!=4)throw new IllegalArgumentException("invalid C border styles");
  return String.valueOf(styles.get(idx));
 }
 private String borderStyleForEdge(BorderEdge edge) {
  switch(Objects.requireNonNull(edge)) {
   case TOP: return border_top_style;
   case RIGHT: return border_right_style;
   case BOTTOM: return border_bottom_style;
   case LEFT: return border_left_style;
  }
  return border_top_style;
 }
 public boolean finalVisible() {
  if(visual==null)return visible;
  long mask=integer(visual,"mask");
  return (mask & 256L)!=0L ? flag(visual,"visible") : visible;
 }
 public String finalDisplay() {
  if(visual==null)return display;
  long mask=integer(visual,"mask");
  return (mask & 512L)!=0L ? String.valueOf(required(visual,"display")) : display;
 }
 public int finalColor(String field) {
  if(visual==null)throw new IllegalStateException("no final visual for placeholder slot");
  return (int)integer(visual,field);
 }
 public boolean hasOutline() {
  return !"LP_OUTLINE_NONE".equals(outline_style) && outline_width > 0.0 && (outline_color >>> 24) != 0;
 }
 public double outlineOutsetCssPx() {
  if (!hasOutline()) return 0.0;
  double ext = outline_width + outline_offset;
  return ext > 0.0 ? ext : 0.0;
 }
 public double resolveTextIndentCssPx(double refWidthCss) {
  if (!"LP_LEN_VALUE".equals(text_indent.kind)) return 0.0;
  double v = text_indent.px + (Double.isFinite(refWidthCss) ? text_indent.pct * refWidthCss : 0.0);
  return Double.isFinite(v) ? v : 0.0;
 }
 public double textShadowOutsetCssPx() {
  double maxOut = 0.0;
  int count = (int)Math.min(text_shadow_count, text_shadows.size());
  for (int i = 0; i < count; i++) {
   NativeFrameSnapshot.Record sh = (NativeFrameSnapshot.Record)text_shadows.get(i);
   int col = (int)integer(sh, "color");
   if ((col >>> 24) == 0) continue;
   double ox = Math.abs(number(sh, "offset_x"));
   double oy = Math.abs(number(sh, "offset_y"));
   double bl = Math.max(0.0, number(sh, "blur"));
   double out = Math.max(ox, oy) + bl * 1.5 + 2.0;
   if (out > maxOut) maxOut = out;
  }
  return maxOut;
 }
 public double textDecorationThicknessCssPx(double fontPx) {
  double fp = Math.max(1.0, fontPx);
  String kind = decorations_in_effect != 0 ? decorations_thickness_kind_in_effect : text_decoration_thickness_kind;
  Length len = decorations_in_effect != 0 ? decorations_thickness_in_effect : text_decoration_thickness;
  if ("LP_TDT_LENGTH".equals(kind)) {
   double v = len.px + len.pct * fp;
   return Math.max(0.5, Double.isFinite(v) ? v : 1.0);
  }
  double def = Math.floor(fp * 0.09 + 0.5);
  return Math.max(1.0, def);
 }
 public double textUnderlineOffsetCssPx(double fontPx) {
  double fp = Math.max(1.0, fontPx);
  if (text_underline_offset_auto || !"LP_LEN_VALUE".equals(text_underline_offset.kind)) {
   return Math.max(0.5, fp * 0.03);
  }
  double v = text_underline_offset.px + text_underline_offset.pct * fp;
  return Double.isFinite(v) ? v : Math.max(0.5, fp * 0.03);
 }
 public double textUnderlineYOffsetPx(double descentPx, double fontPx, double density) {
  double fp = Math.max(1.0, fontPx);
  long tup = text_underline_position;
  if ((tup & 2L) != 0L) {
   double off = text_underline_offset_auto ? 0.0 : textUnderlineOffsetCssPx(fp) * density;
   return (descentPx > 0.0 ? descentPx : fp * 0.22 * density) + off;
  }
  if ((tup & 1L) != 0L) {
   double fromFont = Math.max(0.5, fp * 0.08) * density;
   return text_underline_offset_auto ? fromFont : textUnderlineOffsetCssPx(fp) * density;
  }
  return textUnderlineOffsetCssPx(fp) * density;
 }
 public String resolvedTextAlign() {
  if ("LP_TA_START".equals(text_align)) return direction_rtl ? "LP_TA_RIGHT" : "LP_TA_LEFT";
  if ("LP_TA_END".equals(text_align)) return direction_rtl ? "LP_TA_LEFT" : "LP_TA_RIGHT";
  return text_align;
 }
 public String effectiveLastLineAlign() {
  if ("LP_TAL_START".equals(text_align_last)) return direction_rtl ? "LP_TA_RIGHT" : "LP_TA_LEFT";
  if ("LP_TAL_END".equals(text_align_last)) return direction_rtl ? "LP_TA_LEFT" : "LP_TA_RIGHT";
  if ("LP_TAL_LEFT".equals(text_align_last)) return "LP_TA_LEFT";
  if ("LP_TAL_RIGHT".equals(text_align_last)) return "LP_TA_RIGHT";
  if ("LP_TAL_CENTER".equals(text_align_last)) return "LP_TA_CENTER";
  if ("LP_TAL_JUSTIFY".equals(text_align_last)) return "LP_TA_JUSTIFY";
  if ("LP_TA_JUSTIFY".equals(text_align)) return direction_rtl ? "LP_TA_RIGHT" : "LP_TA_LEFT";
  return resolvedTextAlign();
 }
 public boolean hasCustomTextAlignLast() {
  if ("LP_TAL_AUTO".equals(text_align_last)) return false;
  return !effectiveLastLineAlign().equals(resolvedTextAlign()) || "LP_TAL_JUSTIFY".equals(text_align_last);
 }
 public boolean hasTextEmphasis() {
  if (text_emphasis_shape == null || "LP_TE_SHAPE_NONE".equals(text_emphasis_shape)) return false;
  if ("LP_TE_SHAPE_STRING".equals(text_emphasis_shape)) return text_emphasis_str != null && !text_emphasis_str.isEmpty();
  return true;
 }
 public String textEmphasisMark(boolean isVertical) {
  String sh = text_emphasis_shape;
  if (sh == null || "LP_TE_SHAPE_NONE".equals(sh)) return "";
  if ("LP_TE_SHAPE_STRING".equals(sh)) return text_emphasis_str != null ? text_emphasis_str : "";
  if ("LP_TE_SHAPE_AUTO".equals(sh)) sh = isVertical ? "LP_TE_SHAPE_SESAME" : "LP_TE_SHAPE_CIRCLE";
  boolean open = text_emphasis_open;
  if ("LP_TE_SHAPE_DOT".equals(sh)) return open ? "\u25E6" : "\u2022";
  if ("LP_TE_SHAPE_CIRCLE".equals(sh)) return open ? "\u25CB" : "\u25CF";
  if ("LP_TE_SHAPE_DOUBLE_CIRCLE".equals(sh)) return open ? "\u25CE" : "\u25C9";
  if ("LP_TE_SHAPE_TRIANGLE".equals(sh)) return open ? "\u25B3" : "\u25B2";
  if ("LP_TE_SHAPE_SESAME".equals(sh)) return open ? "\uFE46" : "\uFE45";
  return "";
 }
 public int resolveTextEmphasisColor(int glyphColor) {
  return text_emphasis_color_is_current ? glyphColor : text_emphasis_color;
 }
 public static boolean shouldMarkEmphasisCp(int cp) {
  if (cp <= 0x20 || (cp >= 0x7F && cp <= 0xA0)) return false;
  if (cp == 0x00AD || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200F) ||
      cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F ||
      cp == 0x3000 || cp == 0xFEFF || cp == 0xFFFC) return false;
  if (cp < 0x80) {
   if (cp == '#' || cp == '%' || cp == '&' || cp == '@') return true;
   return (cp >= '0' && cp <= '9') || (cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z') ||
          cp == '$' || cp == '+' || cp == '<' || cp == '=' || cp == '>' ||
          cp == '^' || cp == '`' || cp == '|' || cp == '~';
  }
  if (cp == 0x00A7 || cp == 0x00B6 || cp == 0x2030 || cp == 0x2031 || cp == 0x204A) return true;
  if (cp == 0x00A1 || cp == 0x00AB || cp == 0x00B7 || cp == 0x00BB || cp == 0x00BF) return false;
  if ((cp >= 0x2010 && cp <= 0x2027) || (cp >= 0x2032 && cp <= 0x2049) ||
      (cp >= 0x204B && cp <= 0x205E)) return false;
  if (cp >= 0x3001 && cp <= 0x301F) return false;
  if ((cp >= 0xFF01 && cp <= 0xFF0F && cp != 0xFF03 && cp != 0xFF05 && cp != 0xFF06) ||
      (cp >= 0xFF1A && cp <= 0xFF1F) || (cp >= 0xFF3B && cp <= 0xFF3F) ||
      (cp >= 0xFF5B && cp <= 0xFF65)) return false;
  return true;
 }
 public boolean usedColorSchemeIsDark(boolean viewportDark) {
  boolean hasL = (color_scheme_flags & 1L) != 0L;
  boolean hasD = (color_scheme_flags & 2L) != 0L;
  if (hasL && !hasD) return false;
  if (hasD && !hasL) return true;
  if (hasL && hasD) return viewportDark;
  return false;
 }
 public int resolveCaretColor() {
  if ("LP_COLOR_MODE_COLOR".equals(caret_color_mode)) return caret_color;
  return color;
 }
 public boolean hasAccentColor() {
  return !"LP_COLOR_MODE_AUTO".equals(accent_color_mode);
 }
 public int resolveAccentColor() {
  if ("LP_COLOR_MODE_CURRENTCOLOR".equals(accent_color_mode)) return color;
  return accent_color;
 }

 static Object required(NativeFrameSnapshot.Record r,String k) { if(!r.fields.containsKey(k))throw new IllegalArgumentException("missing C field: "+k);return r.get(k); }
 static double number(NativeFrameSnapshot.Record r,String k) {return ((Number)required(r,k)).doubleValue();}
 static long integer(NativeFrameSnapshot.Record r,String k) {return ((Number)required(r,k)).longValue();}
 static boolean flag(NativeFrameSnapshot.Record r,String k) {return (Boolean)required(r,k);}
 static NativeFrameSnapshot.Record record(NativeFrameSnapshot.Record r,String k) {return (NativeFrameSnapshot.Record)required(r,k);}
 static String symbol(NativeFrameSnapshot.Record r,String k,String... allowed) {Object v=required(r,k);for(String a:allowed)if(a.equals(v))return a;throw new IllegalArgumentException("unsupported C enum "+k+": "+v);}
}
