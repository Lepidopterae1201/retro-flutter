/// What remains of a song after keeping or removing [start] until [end], all in
/// milliseconds.
class CutPlan {
  const CutPlan(this.start, this.end, this.duration, {required this.remove});

  final int start, end, duration;
  final bool remove;

  int get length => remove ? duration - (end - start) : end - start;

  /// The moment of the original heard at [position] of the result.
  int original(int position) {
    if (!remove) return start + position;
    return position < start ? position : position + (end - start);
  }

  /// Where a moment of the original ends up; null when it was cut away.
  int? move(int position) {
    if (!remove) {
      return position >= start && position < end ? position - start : null;
    }
    if (position < start) return position;
    return position < end ? null : position - (end - start);
  }

  bool keeps(int position) => move(position) != null;
}
