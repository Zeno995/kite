enum Sport {
  kite,
  wing;

  static Sport fromName(String name) => Sport.values.byName(name);
}
