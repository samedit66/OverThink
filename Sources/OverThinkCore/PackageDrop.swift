import Foundation

package struct PackageDrop {
  package let source, target: Container?
  package let frame, landing: CGRect
  package let keeping: Bool
}

extension Preview {
  // orderedContainers is breadth-first. Ignore folded packages and their hidden children.
  package func packageAtCenter(of frame: CGRect, in diagram: Diagram) -> Container? {
    let point = CGPoint(x: frame.midX, y: frame.midY)
    return diagram.orderedContainers.last { box in
      guard box.collapsed != true, let bounds = containerFrames[box.id] else { return false }
      return bounds.contains(point) && point.y >= bounds.minY + 28
    }
  }

  /// Try nearby unobstructed positions without crossing the intended package boundary.
  func landing(_ card: CGRect, for id: UUID, in diagram: Diagram, target: Container?) -> CGRect {
    let obstacles = frames.filter { $0.key != id }.values.map { $0.insetBy(dx: -10, dy: -10) }
    var area = target.flatMap { containerFrames[$0.id] }?.insetBy(dx: 12, dy: 12)
    if var r = area {
      r.origin.y += 28
      r.size.height -= 28
      area = r.width >= card.width && r.height >= card.height ? r : nil
    }
    func clamp(_ r: CGRect) -> CGRect {
      guard let area else { return r }
      return CGRect(
        x: max(area.minX, min(r.minX, area.maxX - r.width)),
        y: max(area.minY, min(r.minY, area.maxY - r.height)), width: r.width, height: r.height)
    }
    func valid(_ r: CGRect) -> Bool {
      packageAtCenter(of: r, in: diagram)?.id == target?.id
    }
    let preferred = clamp(card)
    if valid(preferred) && !obstacles.contains(where: { $0.intersects(preferred) }) {
      return preferred
    }
    var best: CGRect?
    var overflow: CGRect?
    var extraDistance = CGFloat.infinity
    var distance = CGFloat.infinity
    var candidates = obstacles
    candidates += containerFrames.filter { $0.key != target?.id }.values.map {
      $0.insetBy(dx: -10, dy: -10)
    }
    for obstacle in candidates {
      for origin in [
        CGPoint(x: obstacle.minX - card.width - 1, y: preferred.minY),
        CGPoint(x: obstacle.maxX + 1, y: preferred.minY),
        CGPoint(x: preferred.minX, y: obstacle.minY - card.height - 1),
        CGPoint(x: preferred.minX, y: obstacle.maxY + 1),
      ] {
        let candidate = CGRect(origin: origin, size: card.size)
        let r = clamp(candidate)
        // If the package is full, allow its right or bottom edge to grow on release.
        if best == nil, let area, candidate != r, candidate.minX >= area.minX,
          candidate.minY >= area.minY, valid(candidate),
          !obstacles.contains(where: { $0.intersects(candidate) }),
          hypot(candidate.midX - card.midX, candidate.midY - card.midY) < extraDistance
        {
          overflow = candidate
          extraDistance = hypot(candidate.midX - card.midX, candidate.midY - card.midY)
        }
        let d = hypot(r.midX - card.midX, r.midY - card.midY)
        if d < distance, valid(r), !obstacles.contains(where: { $0.intersects(r) }) {
          best = r
          distance = d
        }
      }
    }
    return best ?? overflow ?? (valid(preferred) ? preferred : card)
  }
}

extension CanvasMove {
  package func packageDrop(for id: UUID, in diagram: Diagram) -> PackageDrop? {
    guard diagram.type == .class, !base.containerFrames.isEmpty, ids.contains(id),
      let frame = base.frames[id], let node = diagram.nodes.first(where: { $0.elementId == id })
    else { return nil }
    let card = frame.offsetBy(dx: delta.width, dy: delta.height)
    let source = diagram.containers?.first { $0.id == node.container }
    let target = keepPackage ? source : base.packageAtCenter(of: card, in: diagram)
    let snap = ids.count == 1 && target?.id != source?.id
    let final = snap ? base.landing(card, for: id, in: diagram, target: target) : card
    return PackageDrop(
      source: source, target: target, frame: card, landing: final, keeping: keepPackage)
  }
}

extension Project {
  package func packageName(_ box: Container) -> String {
    document.model.packagePath(box.packageId) ?? box.name
  }
}

extension Preview {
  package func movingClass(_ id: UUID, to box: Container?, in diagram: Diagram, project: Project)
    throws -> Project
  {
    guard diagram.type == .class, let card = frames[id] else { throw ProjectError("Missing class") }
    var proposed = card
    if let box, let r = containerFrames[box.id] {
      proposed.origin = CGPoint(x: r.minX + 16, y: r.minY + 44)
    } else {
      proposed.origin.x = (containerFrames.values.map(\.maxX).max() ?? card.minX) + 32
    }
    let final = landing(proposed, for: id, in: diagram, target: box)
    let move = CanvasMove(
      [id], by: CGSize(width: final.minX - card.minX, height: final.minY - card.minY), from: self)
    return try move.apply(to: project, in: diagram.id, explicitTarget: box)
  }
}
