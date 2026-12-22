import UIKit

@MainActor final class RallyRecordsView: UITableViewController {
  private let sections = [
    ("FAHRLEISTUNG",["speed","distance"]),
    ("STUNTS",["long","high","air","drift","two","flips","single"]),
    ("KOMBINATIONEN",["chain","factor","bank","total"])
  ]
  private var values: [String:RallyBest] = [:]
  private let sunset = UIColor(red:1,green:0.36,blue:0.58,alpha:1)
  override func viewDidLoad() {
    super.viewDidLoad()
    RallyRecords.shared.flush()
    values = RallyRecords.shared.best
    title = "REKORDE"
    navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem:.done,target:self,action:#selector(close))
    navigationController?.navigationBar.tintColor = sunset
    tableView.backgroundColor = UIColor(red:0.046,green:0.034,blue:0.095,alpha:1)
    tableView.rowHeight = 59
  }
  @objc private func close() { dismiss(animated:true) }
  override func numberOfSections(in tableView:UITableView) -> Int { sections.count }
  override func tableView(_ tableView:UITableView,numberOfRowsInSection section:Int) -> Int {
    sections[section].1.count
  }
  override func tableView(_ tableView:UITableView,titleForHeaderInSection section:Int) -> String? {
    sections[section].0
  }
  override func tableView(_ tableView:UITableView,willDisplayHeaderView view:UIView,forSection section:Int) {
    (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = sunset
  }
  override func tableView(_ tableView:UITableView,cellForRowAt indexPath:IndexPath) -> UITableViewCell {
    let key = sections[indexPath.section].1[indexPath.row]
    let cell = tableView.dequeueReusableCell(withIdentifier:"best") ??
      UITableViewCell(style:.subtitle,reuseIdentifier:"best")
    cell.backgroundColor = UIColor(white:1,alpha:0.07)
    cell.selectionStyle = .none
    cell.textLabel?.text = RallyTrick.title(key)
    cell.textLabel?.font = .systemFont(ofSize:15,weight:.heavy)
    cell.detailTextLabel?.textColor = .lightGray
    cell.detailTextLabel?.adjustsFontSizeToFitWidth = true
    let value = cell.accessoryView as? UILabel ?? UILabel()
    value.font = .monospacedDigitSystemFont(ofSize:18,weight:.bold)
    if let best = values[key] {
      value.text = RallyTrick.format(key,best.value)
      value.textColor = UIColor(red:1,green:0.82,blue:0.32,alpha:1)
      let date = best.date.formatted(date:.numeric,time:.omitted)
      cell.detailTextLabel?.text = ([best.vehicle]+best.upgrades+[date]).filter { !$0.isEmpty }.joined(separator:" · ")
    } else {
      value.text = "—"; value.textColor = .secondaryLabel
      cell.detailTextLabel?.text = nil
    }
    value.sizeToFit()
    cell.accessoryView = value
    return cell
  }
}
